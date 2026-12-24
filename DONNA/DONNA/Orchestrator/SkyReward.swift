import Foundation
import SwiftData

/// The light behind the hills grows with every week (WeekGoal), the running one included. When it
/// is full it becomes a find right away; what is missing simply carries over. Nothing ever goes down or expires.
/// Finds and weeks are kept as preferences, so backup and restore already cover them.
@MainActor
enum SkyReward {
    static let keyPrefix = "skyfind_"
    static let lightPrefix = "skylight_"
    static let layoutKey = "skylayout"

    struct Waiting: Equatable, Identifiable {
        let week: String
        /// Completion times, oldest first: each is a star of its own.
        let stars: [Date]
        var id: String { week }
    }

    struct State {
        /// From all weeks so far, this one included, minus what finds have used.
        var light: Double
        /// What this week adds so far (already part of light).
        var current: Double
        var goals: [WeekGoal]
        var waiting: Waiting?
        /// 0…1 for the picture.
        var shown: Double { min(1, light) }
    }

    static var iso: Calendar {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = .current
        return cal
    }

    static func week(_ date: Date) -> String {
        let c = iso.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(format: "%d-W%02d", c.yearForWeekOfYear ?? 0, c.weekOfYear ?? 0)
    }

    /// In the order they were found.
    static func finds(in preferences: [Preference]) -> [SkyFind] {
        preferences.filter { $0.key.hasPrefix(keyPrefix) }
            .compactMap { try? JSONDecoder().decode(SkyFind.self, from: Data($0.value.utf8)) }
            .sorted { $0.week.compare($1.week, options: .numeric) == .orderedAscending }
    }
    static func finds(modelContext: ModelContext) -> [SkyFind] { finds(in: (try? modelContext.fetch(FetchDescriptor<Preference>())) ?? []) }

    static func layout(modelContext: ModelContext) -> SkyLayout {
        let stored = ((try? modelContext.fetch(FetchDescriptor<Preference>())) ?? []).first { $0.key == layoutKey }
        return stored.flatMap { try? JSONDecoder().decode(SkyLayout.self, from: Data($0.value.utf8)) } ?? .automatic(finds(modelContext: modelContext))
    }

    static func save(_ layout: SkyLayout, modelContext: ModelContext) {
        guard let data = try? JSONEncoder().encode(layout) else { return }
        _ = CommandHandler(modelContext: modelContext).execute(.keepSkyFind(key: layoutKey, value: String(decoding: data, as: UTF8.self)))
        WidgetBridge.refresh(modelContext: modelContext)
    }

    static func restDays(_ preferences: [Preference]) -> Set<String> {
        Set(preferences.map(\.key).filter { $0.hasPrefix(CommandHandler.recoveryKeyPrefix) }.map { String($0.dropFirst(CommandHandler.recoveryKeyPrefix.count)) })
    }

    /// A week is over at its look back on Sunday, not at midnight.
    static func isOver(_ span: DateInterval, now: Date, defaults: UserDefaults = .standard) -> Bool {
        if now >= span.end { return true }
        let time = Date(timeIntervalSinceReferenceDate: defaults.object(forKey: ProactiveMonitor.weeklySummaryTimeKey) as? Double ?? ProactiveMonitor.defaultWeeklySummaryTime)
        guard let sunday = iso.date(byAdding: .day, value: 6, to: span.start),
              let opens = iso.date(bySettingHour: iso.component(.hour, from: time), minute: iso.component(.minute, from: time), second: 0, of: sunday) else { return false }
        return now >= opens
    }

    /// The last four weeks as the data has them now. A find collected during a week starts a new
    /// section of it: its completions (by `completedAt`) count from zero against the same targets,
    /// each section capped as a whole week is. The week's share is the sum of its sections, and
    /// `goals` are those of the last one. Old finds without `found` or `cost` split nothing.
    private static func recent(_ occurrences: [RoutineOccurrence], _ preferences: [Preference], now: Date, defaults: UserDefaults) -> [(key: String, share: Double, isOver: Bool, goals: [WeekGoal])] {
        let rest = restDays(preferences)
        let moments = finds(in: preferences).filter { $0.cost != nil }.compactMap(\.found).sorted()
        return [3, 2, 1, 0].compactMap { back in
            guard let day = iso.date(byAdding: .weekOfYear, value: -back, to: now), let span = iso.dateInterval(of: .weekOfYear, for: day) else { return nil }
            let cuts = moments.filter { span.start <= $0 && $0 < span.end }
            let bounds: [Date?] = [nil] + cuts.map { $0 } + [nil]
            let sections = zip(bounds, bounds.dropFirst()).map { WeekGoal.goals(in: occurrences, week: span, restDays: rest, section: ($0, $1)) }
            guard let goals = sections.last, WeekGoal.share(goals) != nil else { return nil }
            let share = sections.reduce(0) { $0 + (WeekGoal.share($1) ?? 0) }
            return (week(span.start), share, isOver(span, now: now, defaults: defaults), goals)
        }
    }

    private static func stored(_ preferences: [Preference]) -> [String: Double] {
        Dictionary(preferences.filter { $0.key.hasPrefix(lightPrefix) }.compactMap { p in Double(p.value).map { (String(p.key.dropFirst(lightPrefix.count)), $0) } }, uniquingKeysWith: max)
    }

    static func state(occurrences: [RoutineOccurrence], preferences: [Preference], now: Date, defaults: UserDefaults = .standard) -> State {
        let finds = finds(in: preferences)
        let recent = recent(occurrences, preferences, now: now, defaults: defaults)
        var weeks = stored(preferences)
        // The running week counts at once: a find should not have to wait for Sunday. Once a find
        // has used it, open() writes it down, so it cannot shrink afterwards.
        for item in recent { weeks[item.key] = max(weeks[item.key] ?? 0, item.share) }
        // Weeks that already gave a find under the first rule are used up.
        for find in finds where find.cost == nil { weeks[find.week] = nil }
        let light = max(0, weeks.values.reduce(0, +) - finds.reduce(0) { $0 + ($1.cost ?? 0) })
        let running = recent.first { !$0.isOver }

        var waiting: Waiting?
        if light > 0.999 {
            let key = week(now)
            let taken = finds.filter { $0.week == key || $0.week.hasPrefix(key + "-") }.count
            let since = finds.compactMap(\.found).max() ?? .distantPast
            let done = occurrences.filter { $0.status == .completed }.map { $0.completedAt ?? $0.scheduledDate }.filter { $0 <= now }.sorted()
            let new = done.filter { $0 > since }
            waiting = Waiting(week: taken == 0 ? key : "\(key)-\(taken + 1)", stars: Array((new.isEmpty ? done : new).suffix(40)))
        }
        return State(light: light, current: running?.share ?? 0, goals: running?.goals ?? [], waiting: waiting)
    }

    static func state(modelContext: ModelContext, now: Date = Date()) -> State {
        state(occurrences: (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [],
              preferences: (try? modelContext.fetch(FetchDescriptor<Preference>())) ?? [], now: now)
    }

    /// Writes finished weeks down, so deleting a routine later takes nothing away.
    static func settle(modelContext: ModelContext, now: Date = Date(), defaults: UserDefaults = .standard, running: Bool = false) {
        let preferences = (try? modelContext.fetch(FetchDescriptor<Preference>())) ?? []
        let known = stored(preferences)
        let handler = CommandHandler(modelContext: modelContext)
        for item in recent((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [], preferences, now: now, defaults: defaults)
        where (item.isOver || running) && item.share > (known[item.key] ?? 0) + 0.001 {
            _ = handler.execute(.keepSkyFind(key: lightPrefix + item.key, value: String(format: "%.4f", item.share)))
        }
    }

    /// Stored right away: closing the animation neither loses the find nor draws again.
    static func open(_ waiting: Waiting, modelContext: ModelContext, now: Date = Date(), roll: Double = .random(in: 0..<1), pick: Double = .random(in: 0..<1)) -> SkyFind? {
        let owned = finds(modelContext: modelContext)
        if let there = owned.first(where: { $0.week == waiting.week }) { return there }
        // The running week too: what this find used stays used, even if the week gets harder later.
        settle(modelContext: modelContext, now: now, running: true)
        // The new one goes nowhere until the user says so.
        save(layout(modelContext: modelContext), modelContext: modelContext)
        let find = SkyFind.draw(week: waiting.week, owned: owned, roll: roll, pick: pick, seed: Int.random(in: 0..<1_000_000), now: now)
        guard let data = try? JSONEncoder().encode(find),
              case .success = CommandHandler(modelContext: modelContext).execute(.keepSkyFind(key: keyPrefix + waiting.week, value: String(decoding: data, as: UTF8.self))) else { return nil }
        WidgetBridge.refresh(modelContext: modelContext)
        return find
    }
}
