import Foundation
import SwiftData

/// The find of a week: waits from the weekly look back on until it is opened, and does not expire.
/// Kept as a preference, so backup and restore already cover it.
@MainActor
enum SkyReward {
    static let keyPrefix = "skyfind_"

    struct Waiting: Equatable, Identifiable {
        let week: String
        /// Completion times, oldest first: each is a star of its own.
        let stars: [Date]
        var id: String { week }
    }

    private static var iso: Calendar {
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
            .sorted { $0.week < $1.week }
    }
    static func finds(modelContext: ModelContext) -> [SkyFind] { finds(in: (try? modelContext.fetch(FetchDescriptor<Preference>())) ?? []) }

    /// The oldest week of the last four that is over (or at its look back on Sunday) and has enough stars.
    static func waiting(occurrences: [RoutineOccurrence], finds: [SkyFind], now: Date, defaults: UserDefaults = .standard) -> Waiting? {
        let cal = iso
        let done = occurrences.filter { $0.status == .completed }.map { $0.completedAt ?? $0.scheduledDate }.filter { $0 <= now }.sorted()
        for back in [3, 2, 1, 0] {
            guard let day = cal.date(byAdding: .weekOfYear, value: -back, to: now), let span = cal.dateInterval(of: .weekOfYear, for: day) else { continue }
            if back == 0 {
                let time = Date(timeIntervalSinceReferenceDate: defaults.object(forKey: ProactiveMonitor.weeklySummaryTimeKey) as? Double ?? ProactiveMonitor.defaultWeeklySummaryTime)
                guard let sunday = cal.date(byAdding: .day, value: 6, to: span.start),
                      let opens = cal.date(bySettingHour: cal.component(.hour, from: time), minute: cal.component(.minute, from: time), second: 0, of: sunday), now >= opens else { continue }
            }
            let key = week(span.start)
            let stars = done.filter { $0 >= span.start && $0 < span.end }
            if stars.count >= SkyFind.minimumStars, !finds.contains(where: { $0.week == key }) { return Waiting(week: key, stars: stars) }
        }
        return nil
    }

    /// Stored right away: closing the animation neither loses the find nor draws again.
    static func open(_ waiting: Waiting, modelContext: ModelContext, roll: Double = .random(in: 0..<1), pick: Double = .random(in: 0..<1)) -> SkyFind? {
        let owned = finds(modelContext: modelContext)
        if let there = owned.first(where: { $0.week == waiting.week }) { return there }
        let find = SkyFind.draw(week: waiting.week, stars: waiting.stars.count, owned: owned, roll: roll, pick: pick, seed: Int.random(in: 0..<1_000_000))
        guard let data = try? JSONEncoder().encode(find),
              case .success = CommandHandler(modelContext: modelContext).execute(.keepSkyFind(key: keyPrefix + waiting.week, value: String(decoding: data, as: UTF8.self))) else { return nil }
        WidgetBridge.refresh(modelContext: modelContext)
        return find
    }
}
