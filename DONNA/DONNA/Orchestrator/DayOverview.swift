import Foundation

/// The day in one sentence, for the evening, the morning and „Was steht heute an?".
/// One rule instead of a setting: what takes up part of the day is named like an appointment
/// (sport, learning, own routines from half an hour on). What has to be taken is only named in
/// the morning. Care, food and sleep run along without a word.
@MainActor
enum DayOverview {
    static func isListed(_ occ: RoutineOccurrence) -> Bool {
        guard let routine = occ.routine, routine.isActive, occ.status == .scheduled, occ.kind == .build else { return false }
        switch routine.category {
        case .sport, .learning: return true
        case .custom: return occ.minutes >= 30
        case .skincare, .nutrition, .sleep: return false
        }
    }

    /// `after`: only what starts later is named („Hallo. Heute noch: …" at noon, run 3 R3-05).
    static func sentence(of day: Date, label: String, events: [CalendarEvent], occurrences: [RoutineOccurrence], tasks: [DONNATask], after: Date? = nil) -> String {
        let cal = Calendar.current
        let today = events.filter { $0.occurs(on: day) }
        let routines = occurrences.filter { isListed($0) && cal.isDate($0.scheduledDate, inSameDayAs: day) }
        let allTimed = today.filter { !$0.isAnnual && !$0.spansWholeDay }.map { (start: $0.startTime, title: $0.title) }
            + routines.filter(NotificationPlanner.hasTime).map { (start: $0.scheduledDate, title: $0.title) }
        let timed = allTimed.filter { after == nil || $0.start >= after! }
        let isLater = timed.count < allTimed.count
        let entries = timed.sorted { ($0.start, $0.title) < ($1.start, $1.title) }.map { "\($0.title) um \(DayPlan.clock($0.start))" }
            + routines.filter { !NotificationPlanner.hasTime($0) }.map { "\($0.title) ohne feste Uhrzeit" }
            + today.filter { $0.isAnnual || $0.spansWholeDay }.map { "\($0.title) (ganztägig)" }

        var text = switch entries.count {
        case 0: isLater ? "\(label) steht nichts Festes mehr an." : "\(label) steht nichts Festes an."
        case 1...3: isLater ? "\(label) noch: \(list(entries))." : "\(label): \(list(entries))."
        default: isLater ? "\(label) noch: \(entries.count) Einträge, zuerst \(entries[0])." : "\(label): \(entries.count) Einträge, zuerst \(entries[0])."
        }
        let open = tasks.filter { $0.status == .open }
        let due = open.filter { $0.dueDate.map { cal.isDate($0, inSameDayAs: day) } == true }
            .sorted { ($0.dueTimeIncluded ? $0.dueDate! : .distantFuture, $0.title) < ($1.dueTimeIncluded ? $1.dueDate! : .distantFuture, $1.title) }
            .map { $0.dueTimeIncluded ? "\($0.title) um \(DayPlan.clock($0.dueDate!))" : $0.title }
        switch due.count {
        case 0: break
        case 1...3: text += " Zu erledigen: \(list(due))."
        default: text += " \(due.count) Aufgaben sind fällig, zuerst \(due[0])."
        }
        // At most one task with time left, on the calmest day it has from today on
        // (a day that has passed unused moves the suggestion to the next calm one).
        let suits = open.filter { $0.isWindow && $0.isInWindow(day) && !cal.isDate($0.dueDate!, inSameDayAs: day) }
            .sorted { ($0.dueDate!, $0.title) < ($1.dueDate!, $1.title) }
            .first { TaskWindow.quietDay(of: $0, from: .now, events: events).map { cal.isDate($0, inSameDayAs: day) } == true }
        if let suits { text += " \(label) passt gut für \(suits.title), Zeit ist bis \(TaskWindow.day(suits.dueDate!))." }
        return text
    }

    /// „Dazu: Supplements um 09:00." nil if there is nothing open.
    static func must(of day: Date, occurrences: [RoutineOccurrence]) -> String? {
        let open = occurrences.filter { $0.status == .scheduled && $0.routine?.isActive == true && $0.kind == .must && Calendar.current.isDate($0.scheduledDate, inSameDayAs: day) }
        guard !open.isEmpty else { return nil }
        let times = Dictionary(grouping: open, by: \.scheduledDate).sorted { $0.key < $1.key }.map { date, items in
            list(items.map(\.title).sorted()) + (NotificationPlanner.hasTime(items[0]) ? " um \(DayPlan.clock(date))" : "")
        }
        return "Dazu: \(times.joined(separator: ", "))."
    }

    private static func list(_ items: [String]) -> String { items.formatted(.list(type: .and).locale(Locale(identifier: "de_DE"))) }
}
