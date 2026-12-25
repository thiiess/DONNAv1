import Foundation
import SwiftData

/// Fits the plan to real life, always as a question: shorter when the real time is shorter,
/// a little more after three good weeks, easier after two in which it hardly happened.
@MainActor
enum PlanFit {
    private static let askedKey = "planfit_asked"
    /// The same routine is not asked about again for four weeks.
    private static let pause: TimeInterval = 28 * 86_400

    static func markAsked(_ key: String, now: Date = Date(), defaults: UserDefaults = .standard) {
        var asked = (defaults.dictionary(forKey: askedKey) as? [String: Double] ?? [:]).filter { now.timeIntervalSince1970 - $0.value < pause }
        asked[routinePart(key)] = now.timeIntervalSince1970
        defaults.set(asked, forKey: askedKey)
    }
    private static func routinePart(_ key: String) -> String { String(key.split(separator: "_").last ?? "") }

    static func hint(modelContext: ModelContext, now: Date = Date(), defaults: UserDefaults = .standard) -> Hint? {
        let asked = defaults.dictionary(forKey: askedKey) as? [String: Double] ?? [:]
        let routines = ((try? modelContext.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []).filter { routine in
            routine.isActive && now.timeIntervalSince1970 - (asked[routine.id.uuidString] ?? 0) >= pause
        }
        let rest = SkyReward.restDays((try? modelContext.fetch(FetchDescriptor<Preference>())) ?? [])
        for routine in routines { if let hint = kind(routine) { return hint } }
        for routine in routines where routine.kind == .build { if let hint = shorter(routine, now: now) { return hint } }
        for routine in routines where routine.kind == .build { if let hint = easier(routine, rest: rest, modelContext: modelContext, now: now, defaults: defaults) { return hint } }
        // Never „a little more" in a week with a recovery day or „Keine Kraft" (run 3, R3-12).
        guard !hardWeek(modelContext: modelContext, rest: rest, now: now) else { return nil }
        for routine in routines where routine.kind == .build { if let hint = more(routine, rest: rest, now: now, defaults: defaults) { return hint } }
        return nil
    }

    /// The last seven days had a recovery day or a routine left out with „Keine Kraft".
    static func hardWeek(modelContext: ModelContext, rest: Set<String>? = nil, now: Date) -> Bool {
        let cal = Calendar.current
        let from = cal.date(byAdding: .day, value: -7, to: cal.startOfDay(for: now)) ?? now
        let days = rest ?? SkyReward.restDays((try? modelContext.fetch(FetchDescriptor<Preference>())) ?? [])
        if days.compactMap({ DateFormatter.isoDate.date(from: $0) }).contains(where: { $0 >= from && $0 <= now }) { return true }
        return ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).contains {
            $0.status == .skipped && $0.scheduledDate >= from && $0.scheduledDate <= now
                && ["Keine Kraft", CommandHandler.recoverySkipReason].contains($0.skippedReason ?? "")
        }
    }

    private static func command(_ label: String, _ routine: Routine, minutes: Int) -> HintAction {
        .command(label, WeeklyCheckIn.json(.init(label: label, duration: minutes), routine: routine))
    }

    /// „Kreatin“ was set up before there were kinds.
    private static func kind(_ routine: Routine) -> Hint? {
        let fitting = RoutineKind.suggested(for: routine.title)
        guard routine.kindRaw == nil, fitting != .build, fitting == .must || routine.intervalDays > 1 || routine.frequency == .weekly else { return nil }
        var json = WeeklyCheckIn.json(.init(label: "", duration: 5), routine: routine)
        json["kind"] = fitting.rawValue
        if fitting == .due { json["frequency"] = "custom"; json["intervalDays"] = max(2, routine.intervalDays > 1 ? routine.intervalDays : 7) }
        return Hint(key: "fit_kind_\(routine.id.uuidString)", kind: .routine,
                    text: fitting == .must ? "„\(routine.title)“ klingt nach etwas, das jedes Mal sein muss. Soll ich dann bis zu dreimal erinnern?"
                        : "„\(routine.title)“ klingt nach etwas, das ab und zu fällig ist. Soll das nächste Mal ab dem letzten Mal zählen?",
                    actions: [.command("Ja, „\(fitting.title)“", json), .reject("So lassen")])
    }

    /// „Lernen dauert bei dir meist etwa 2 Stunden."
    private static func shorter(_ routine: Routine, now: Date) -> Hint? {
        let real = routine.occurrences.filter { $0.status == .completed && !$0.isCounted && now.timeIntervalSince($0.scheduledDate) < 28 * 86_400 }
            .sorted { $0.scheduledDate < $1.scheduledDate }.suffix(5).map(\.doneMinutes).sorted()
        guard real.count >= 3 else { return nil }
        let usual = max(5, Int((Double(real[real.count / 2]) / 5).rounded()) * 5)
        guard Double(usual) <= 0.7 * Double(routine.durationMinutes) else { return nil }
        return Hint(key: "fit_short_\(routine.id.uuidString)", kind: .routine,
                    text: "„\(routine.title)“ dauert bei dir meist etwa \(WeekGoal.length(usual)), geplant sind \(WeekGoal.length(routine.durationMinutes)). Soll ich künftig \(WeekGoal.length(usual)) einplanen?",
                    actions: [command("\(WeekGoal.length(usual)) planen", routine, minutes: usual), .reject("So lassen")])
    }

    /// Finished weeks, newest first; nil where it was not planned.
    private static func weeks(_ count: Int, _ routine: Routine, rest: Set<String>, now: Date, defaults: UserDefaults) -> [WeekGoal?] {
        let cal = SkyReward.iso
        guard let this = cal.dateInterval(of: .weekOfYear, for: now) else { return [] }
        let first = SkyReward.isOver(this, now: now, defaults: defaults) ? 0 : 1
        return (first..<first + count).map { back in
            guard let day = cal.date(byAdding: .weekOfYear, value: -back, to: this.start), let span = cal.dateInterval(of: .weekOfYear, for: day) else { return nil }
            return WeekGoal.goals(in: routine.occurrences, week: span, restDays: rest).first
        }
    }

    private static func easier(_ routine: Routine, rest: Set<String>, modelContext: ModelContext, now: Date, defaults: UserDefaults) -> Hint? {
        let last = weeks(2, routine, rest: rest, now: now, defaults: defaults).compactMap { $0 }
        guard last.count == 2, last.allSatisfy({ $0.target >= 2 && $0.share < 0.5 }) else { return nil }
        let ideas = WeeklyCheckIn.adjustments(for: routine, reason: .other, modelContext: modelContext, now: now).prefix(3)
        guard !ideas.isEmpty else { return nil }
        return Hint(key: "fit_easy_\(routine.id.uuidString)", kind: .routine,
                    text: "„\(routine.title)“ passt gerade nicht so gut in deine Wochen. Würde etwas davon es leichter machen?",
                    actions: ideas.map { .command($0.label, WeeklyCheckIn.json($0, routine: routine)) } + [.reject("So lassen")])
    }

    private static func more(_ routine: Routine, rest: Set<String>, now: Date, defaults: UserDefaults) -> Hint? {
        let last = weeks(3, routine, rest: rest, now: now, defaults: defaults).compactMap { $0 }
        guard last.count == 3, last.allSatisfy({ $0.target >= 1 && $0.share >= 1 }), routine.durationMinutes >= 10, routine.durationMinutes < 180 else { return nil }
        let step = routine.durationMinutes < 30 ? 5 : 10
        return Hint(key: "fit_more_\(routine.id.uuidString)", kind: .routine,
                    text: "„\(routine.title)“ läuft seit drei Wochen. Soll es so bleiben, oder darf es etwas mehr sein?",
                    actions: [HintAction(label: "So lassen", effect: .close), command("\(step) Minuten mehr", routine, minutes: routine.durationMinutes + step)])
    }
}
