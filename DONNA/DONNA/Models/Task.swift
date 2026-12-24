import Foundation
import SwiftData

@Model class DONNATask {
    @Attribute(.unique) var id: UUID
    var title: String
    var notes: String?
    var status: TaskStatus
    var dueDate: Date?
    var dueTimeIncluded: Bool
    var priority: Priority
    var createdAt: Date
    var completedAt: Date?
    var dataLayer: DataLayer
    /// Another task that has to be done first (V2-S6), one level deep.
    var blockedByTaskId: UUID?
    /// „Irgendwann bis …“: the first day of the time the task may be done in. dueDate is then
    /// the last day, without a time. nil for a task on one day or without a date.
    var windowStart: Date?

    init(id: UUID = UUID(), title: String, notes: String? = nil, status: TaskStatus = .open, dueDate: Date? = nil, dueTimeIncluded: Bool = false, priority: Priority = .none, createdAt: Date = Date(), completedAt: Date? = nil, dataLayer: DataLayer = .hot) {
        self.id = id
        self.title = title
        self.notes = notes
        self.status = status
        self.dueDate = dueDate
        self.dueTimeIncluded = dueTimeIncluded
        self.priority = priority
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.dataLayer = dataLayer
    }

    /// The task this one is waiting for, as long as that one is open.
    func blocker(in tasks: [DONNATask]) -> DONNATask? {
        guard let blockedByTaskId else { return nil }
        return tasks.first { $0.id == blockedByTaskId && $0.status == .open }
    }

    /// One level only: not itself, nothing that waits itself, and nothing if others wait for this task.
    static func possibleBlockers(for id: UUID?, in tasks: [DONNATask]) -> [DONNATask] {
        if let id, tasks.contains(where: { $0.status == .open && $0.blockedByTaskId == id }) { return [] }
        return tasks.filter { $0.status == .open && $0.id != id && $0.blocker(in: tasks) == nil }
            .sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
    }
}

extension DONNATask {
    /// To be done some time between windowStart and dueDate.
    var isWindow: Bool { windowStart != nil && dueDate != nil }

    func isInWindow(_ day: Date) -> Bool {
        guard let windowStart, let dueDate else { return false }
        let cal = Calendar.current
        let d = cal.startOfDay(for: day)
        return d >= cal.startOfDay(for: windowStart) && d <= cal.startOfDay(for: dueDate)
    }
}

/// Diese Woche, Naechste Woche, Bis ... for tasks, and the day in between that suits best.
enum TaskWindow {
    private static var week: Calendar { var c = Calendar.current; c.firstWeekday = 2; return c }

    /// From today to Sunday.
    static func thisWeek(from now: Date = .now) -> (start: Date, end: Date) {
        let cal = week
        let today = cal.startOfDay(for: now)
        let monday = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        return (today, cal.date(byAdding: .day, value: 6, to: monday) ?? today)
    }

    /// Monday to Sunday of the coming week.
    static func nextWeek(from now: Date = .now) -> (start: Date, end: Date) {
        let cal = week
        let sunday = thisWeek(from: now).end
        let monday = cal.date(byAdding: .day, value: 1, to: sunday) ?? sunday
        return (monday, cal.date(byAdding: .day, value: 6, to: monday) ?? monday)
    }

    /// The calmest day that is left: fewest minutes of appointments, the earlier one on a tie.
    /// Today only until 17:00, unless it is the last day.
    static func quietDay(of task: DONNATask, from day: Date, events: [CalendarEvent], now: Date = .now) -> Date? {
        guard let start = task.windowStart, let end = task.dueDate else { return nil }
        return quietDay(start: start, end: end, from: day, events: events, now: now)
    }

    static func quietDay(start: Date, end: Date, from day: Date, events: [CalendarEvent], now: Date = .now) -> Date? {
        let cal = Calendar.current
        let last = cal.startOfDay(for: end)
        var d = max(cal.startOfDay(for: start), cal.startOfDay(for: day))
        var best: (day: Date, minutes: Int)?
        while d <= last {
            let skip = cal.isDate(d, inSameDayAs: now) && cal.component(.hour, from: now) >= 17 && d < last
            if !skip {
                let minutes = events.filter { $0.occurs(on: d) && !$0.isAnnual && !$0.spansWholeDay }
                    .reduce(0) { $0 + max(0, Int($1.endTime.timeIntervalSince($1.startTime) / 60)) }
                if best == nil || minutes < best!.minutes { best = (d, minutes) }
            }
            guard let next = cal.date(byAdding: .day, value: 1, to: d) else { break }
            d = next
        }
        return best?.day
    }

    /// "Diese Woche", "Nächste Woche" or "Bis Freitag".
    static func label(_ task: DONNATask, now: Date = .now) -> String {
        guard let start = task.windowStart, let end = task.dueDate else { return "" }
        let cal = Calendar.current
        let this = thisWeek(from: now), next = nextWeek(from: now)
        if cal.isDate(end, inSameDayAs: this.end), cal.startOfDay(for: start) <= this.end { return "Diese Woche" }
        if cal.isDate(end, inSameDayAs: next.end), cal.isDate(start, inSameDayAs: next.start) { return "Nächste Woche" }
        let d = day(end, now: now)
        return "Bis " + (d == "heute" ? "heute" : d == "morgen" ? "morgen" : d)
    }

    static func day(_ date: Date, now: Date = .now) -> String {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return "heute" }
        if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: t) { return "morgen" }
        let style = Date.FormatStyle(locale: Locale(identifier: "de_DE"))
        // More than a week away: the date too, so it is not mistaken for this week.
        if date.timeIntervalSince(now) > 6 * 86_400 { return date.formatted(style.weekday(.wide).day().month(.wide)) }
        return date.formatted(style.weekday(.wide))
    }
}
