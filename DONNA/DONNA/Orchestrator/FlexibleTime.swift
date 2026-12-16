import Foundation
import SwiftData

/// Routines whose time changes („mal morgens, mal abends"): DONNA asks the day before and
/// offers times that fit between the entries of that day.
@MainActor
enum FlexibleTime {

    /// Up to three free starts on the day of `occurrence`, in order.
    static func slots(for occurrence: RoutineOccurrence, modelContext: ModelContext, now: Date = Date()) -> [Date] {
        guard let routine = occurrence.routine else { return [] }
        let cal = Calendar.current
        let day = cal.startOfDay(for: occurrence.scheduledDate)
        let length = TimeInterval(routine.durationMinutes * 60)
        let events = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events)
        let others = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).filter {
            $0.id != occurrence.id && $0.status == .scheduled && $0.routine != nil && NotificationPlanner.hasTime($0) && cal.isDate($0.scheduledDate, inSameDayAs: day)
        }
        let sleep = (try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []
        let detector = ConflictDetector()
        let buffer: TimeInterval = 15 * 60

        func isFree(_ start: Date) -> Bool {
            let end = start.addingTimeInterval(length)
            guard start > now.addingTimeInterval(buffer), cal.isDate(end, inSameDayAs: day) else { return false }
            return !detector.checkTimedEvent(start: start, end: end, against: [], sleepWindows: sleep).hasConflicts
                && !detector.checkTimedEvent(start: start.addingTimeInterval(-buffer), end: end.addingTimeInterval(buffer), against: events, sleepWindows: []).hasConflicts
                && !others.contains { $0.scheduledDate < end.addingTimeInterval(buffer)
                    && start.addingTimeInterval(-buffer) < $0.scheduledDate.addingTimeInterval(TimeInterval(($0.routine?.durationMinutes ?? 30) * 60)) }
        }
        func at(_ minutes: Int) -> Date? { cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) }

        // Half an hour after getting up at the earliest, on the half hour.
        let wake = sleep.filter(\.isProtected).max { $0.date < $1.date }.map { cal.component(.hour, from: $0.wakeTime) * 60 + cal.component(.minute, from: $0.wakeTime) } ?? 7 * 60
        let early = wake < 12 * 60 ? (wake + 30 + 29) / 30 * 30 : 9 * 60
        let anchors: [Int] = switch routine.dayPart {
        case .morning: [early, early + 90, 10 * 60 + 30]
        case .midday:  [12 * 60, 13 * 60 + 30, 15 * 60]
        case .evening: [18 * 60, 19 * 60 + 30, 17 * 60]
        case nil:      [early, 18 * 60, 13 * 60]
        }
        // What worked before comes first.
        let done = routine.occurrences.filter { $0.status == .completed && NotificationPlanner.hasTime($0) }
            .map { cal.component(.hour, from: $0.scheduledDate) * 60 }
        let usual = Dictionary(grouping: done, by: { $0 }).filter { $0.value.count >= 2 }.max { $0.value.count < $1.value.count }?.key

        var result: [Date] = []
        for anchor in ([usual].compactMap { $0 } + anchors) {
            // The nearest free half hour around each wish.
            for shift in [0, 30, -30, 60, -60, 90, 120] {
                guard (0..<24 * 60).contains(anchor + shift), let start = at(anchor + shift), isFree(start),
                      !result.contains(where: { abs($0.timeIntervalSince(start)) < 3600 }) else { continue }
                result.append(start)
                break
            }
        }
        return result.prefix(3).sorted()
    }

    /// What still needs a time: today until eight in the evening, tomorrow from five on.
    static func openQuestion(modelContext: ModelContext, now: Date = Date()) -> RoutineOccurrence? {
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let open = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { $0.status == .scheduled && $0.routine?.isActive == true && $0.routine?.isFlexible == true && !NotificationPlanner.hasTime($0) }
            .sorted { ($0.scheduledDate, $0.routine?.title ?? "") < ($1.scheduledDate, $1.routine?.title ?? "") }
        if hour < 20, let today = open.first(where: { cal.isDate($0.scheduledDate, inSameDayAs: now) }) { return today }
        guard hour >= 17, let tomorrow = cal.date(byAdding: .day, value: 1, to: now) else { return nil }
        return open.first { cal.isDate($0.scheduledDate, inSameDayAs: tomorrow) }
    }

    static func hint(for occurrence: RoutineOccurrence, modelContext: ModelContext, now: Date = Date()) -> Hint? {
        guard let routine = occurrence.routine else { return nil }
        let day = Calendar.current.isDate(occurrence.scheduledDate, inSameDayAs: now) ? "Heute" : "Morgen"
        let times = slots(for: occurrence, modelContext: modelContext, now: now)
        var actions = times.map { start in
            HintAction.command("Um \(clock(start))", DayAdvisor.moveOccurrence(occurrence.id, to: start),
                               done: "„\(routine.title)“ steht \(day.lowercased()) um \(clock(start)) Uhr.")
        }
        actions.append(.command("\(day) nicht", ["type": "skipOccurrences", "occurrenceIDs": [occurrence.id.uuidString]],
                                done: "Alles klar, „\(routine.title)“ entfällt \(day.lowercased())."))
        let text = times.isEmpty
            ? "\(day) ist „\(routine.title)“ dran, aber es ist kaum Platz. Soll es entfallen, oder schreibst du mir eine Uhrzeit?"
            : "\(day) ist „\(routine.title)“ dran, \(routine.durationMinutes) Minuten. Wann passt es dir?"
        return Hint(key: "flex_\(occurrence.id.uuidString)", kind: .timing, text: text, actions: actions)
    }

    static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
