import Foundation
import SwiftData

// MARK: - Planned notification

struct PlannedNotification: Equatable {
    let id: String
    let date: Date
    let title: String
    let body: String
    /// Set only on routine follow-ups: enables the „Erledigt" / „Heute nicht" buttons.
    var occurrenceID: UUID? = nil
    /// Set on task reminders: enables the „Erledigt" button.
    var taskID: UUID? = nil
    /// Times to choose from, as buttons (routines without a fixed time).
    var choices: [Date] = []
    /// Several at once („Muss sein“): the buttons mean all of them.
    var group: [UUID] = []
}

// MARK: - Settings

struct NotificationSettings {
    // Mirror the @AppStorage keys in SettingsView — keep in sync.
    static let briefingEnabledKey = "donna_briefing_enabled"
    static let briefingTimeKey    = "donna_briefing_time"
    static let eveningEnabledKey  = "donna_evening_enabled"
    static let eveningTimeKey     = "donna_evening_time"
    static let followUpEnabledKey = "donna_routine_followup_enabled"

    var morning: DateComponents?
    var evening: DateComponents?
    var followUps = false
    /// „In 1 Stunde" on task reminders (`TaskLater`), by task.
    var taskSnoozes: [UUID: TaskLater.Snooze] = [:]

    static var defaultEveningTime: Double {
        Calendar.current.date(from: DateComponents(hour: 20, minute: 30))?.timeIntervalSinceReferenceDate ?? 0
    }

    init(morning: DateComponents? = nil, evening: DateComponents? = nil, followUps: Bool = false) {
        self.morning = morning
        self.evening = evening
        self.followUps = followUps
    }

    init(defaults: UserDefaults) {
        func time(_ key: String, fallback: DateComponents) -> DateComponents {
            guard defaults.object(forKey: key) != nil else { return fallback }
            return Calendar.current.dateComponents(
                [.hour, .minute], from: Date(timeIntervalSinceReferenceDate: defaults.double(forKey: key)))
        }
        if defaults.bool(forKey: Self.briefingEnabledKey) {
            morning = time(Self.briefingTimeKey, fallback: DateComponents(hour: 7, minute: 30))
        }
        // Evening and follow-ups are on unless switched off: a routine has to be settled somehow.
        if defaults.object(forKey: Self.eveningEnabledKey) as? Bool ?? true {
            evening = time(Self.eveningTimeKey, fallback: DateComponents(hour: 20, minute: 30))
        }
        followUps = defaults.object(forKey: Self.followUpEnabledKey) as? Bool ?? true
        taskSnoozes = TaskLater.snoozes(defaults: defaults)
    }
}

// MARK: - Briefing default (R1-17)

/// The morning briefing used to be off until switched on, so most people never saw it.
/// New users now start with it on. Someone who finished the setup before keeps what they had,
/// and a choice once made is never touched. Nothing here asks for notification permission:
/// the card lives in the chat, the notification only comes if permission was given anyway.
enum BriefingDefault {
    static let onboardingKey = "donna_onboarding_completed"

    static func settle(defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: NotificationSettings.briefingEnabledKey) == nil else { return }
        defaults.set(!defaults.bool(forKey: onboardingKey), forKey: NotificationSettings.briefingEnabledKey)
    }
}

// MARK: - Briefing time

/// The briefing comes when the user gets up, unless they chose another time.
@MainActor
enum BriefingTime {
    private static let adoptedKey = "donna_briefing_time_adopted"

    /// 7:30, before anything is known.
    nonisolated static var fallback: Double {
        Calendar.current.date(from: DateComponents(hour: 7, minute: 30))?.timeIntervalSinceReferenceDate ?? 0
    }

    private static func minutes(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// Moves along with the waking time as long as the briefing still follows it.
    static func wakeTimeChanged(from old: Date?, to new: Date, defaults: UserDefaults = .standard) {
        let key = NotificationSettings.briefingTimeKey
        let current = defaults.object(forKey: key) == nil ? nil : Date(timeIntervalSinceReferenceDate: defaults.double(forKey: key))
        let follows = current.map { minutes($0) == old.map(minutes) || minutes($0) == minutes(Date(timeIntervalSinceReferenceDate: fallback)) } ?? true
        if follows { defaults.set(new.timeIntervalSinceReferenceDate, forKey: key) }
    }

    /// For those who set DONNA up before this rule existed.
    static func adoptWakeTimeOnce(modelContext: ModelContext, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: adoptedKey), let window = ((try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []).max(by: { $0.date < $1.date }) else { return }
        defaults.set(true, forKey: adoptedKey)
        wakeTimeChanged(from: nil, to: window.wakeTime, defaults: defaults)
    }
}

// MARK: - Planner (B6)

/// Decides which notifications DONNA sends in the next 7 days and what they say.
/// Read-only, so it can be tested without the notification center.
///
/// Wording: hand-written lines that rotate by day, combined with facts from the calendar.
/// Apple's on-device model was tested for this on 15.12.2026 and rejected: it repeated
/// itself even with the earlier lines in context. The rotation is deterministic because
/// the plan is rebuilt after every data change and must not reword itself each time.
@MainActor
enum NotificationPlanner {

    /// iOS keeps at most 64 pending notifications per app: 45 + 2 × 7 daily + weekly nudge.
    static let maxReminders = 45
    static let horizonDays = 7

    static func plan(modelContext: ModelContext, settings: NotificationSettings, now: Date = Date()) -> [PlannedNotification] {
        let cal = Calendar.current
        guard let horizon = cal.date(byAdding: .day, value: horizonDays, to: now) else { return [] }

        let tasks = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []).filter { $0.status == .open }
        let events = (try? modelContext.fetch(FetchDescriptor<CalendarEvent>(sortBy: [SortDescriptor(\.startTime)]))) ?? []
        // The overview names what is in the other calendars; reminders for it come from there.
        let allEvents = (events + ExternalCalendars.shared.events).sorted { $0.startTime < $1.startTime }
        let allOccurrences = (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []
        let occurrences = allOccurrences.filter { $0.status == .scheduled && $0.routine?.isActive == true && hasTime($0) }

        var reminders: [PlannedNotification] = []

        let sleepWindow = ((try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []).max { $0.date < $1.date }
        reminders += tasks.compactMap { taskReminder(for: $0, settings: settings, sleep: sleepWindow, now: now) }
        for occ in occurrences where occ.kind == .build {
            reminders.append(.init(id: "routine_reminder_\(occ.id.uuidString)", date: occ.scheduledDate.addingTimeInterval(-15 * 60),
                                   title: occ.title, body: "Um \(clock(occ.scheduledDate)) – wenn es heute passt.", occurrenceID: occ.id))
        }
        reminders += mustReminders(occurrences.filter { $0.kind == .must }, now: now)
        reminders += dueReminders(modelContext: modelContext, now: now)
        reminders += timeQuestions(modelContext: modelContext, evening: settings.evening, now: now, horizon: horizon)
        for event in events where !event.isAnnual && !event.spansWholeDay {
            let prep = event.prepTimeMinutes ?? 0
            reminders.append(.init(id: "event_reminder_\(event.id.uuidString)",
                                   date: event.startTime.addingTimeInterval(TimeInterval(-(prep > 0 ? prep : 15) * 60)),
                                   title: event.title,
                                   body: prep > 0
                                       ? "Zeit zur Vorbereitung – los geht's um \(clock(event.startTime))."
                                       : "Beginnt um \(clock(event.startTime))." + (event.location.map { " Ort: \($0)" } ?? "")))
        }
        if settings.followUps {
            reminders += followUps(for: occurrences.filter { $0.kind == .build }, after: now)
        }

        let sleep = sleepWindow
        var daily: [PlannedNotification] = []
        for offset in 0...horizonDays {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)) else { continue }
            if settings.morning == nil, let nine = at(DateComponents(hour: 9, minute: 0), on: day) {
                for event in events where event.isAnnual && event.occurs(on: day) {
                    reminders.append(.init(id: "event_reminder_\(event.id.uuidString)", date: nine, title: "Heute", body: event.title))
                }
            }
            if let time = settings.morning, let fire = at(notBeforeWaking(time, window: sleep), on: day) {
                daily.append(.init(id: "morning_\(dayNumber(day))", date: fire, title: "Guten Morgen",
                                   body: ([DayOverview.sentence(of: day, label: "Heute", events: allEvents, occurrences: allOccurrences, tasks: tasks),
                                           DayOverview.must(of: day, occurrences: allOccurrences)].compactMap { $0 }.joined(separator: " "))
                                       + " " + pick(morningLines, day: day)))
            }
            if let time = settings.evening, let fire = at(time, on: day),
               let tomorrow = cal.date(byAdding: .day, value: 1, to: day) {
                daily.append(.init(id: "evening_\(dayNumber(day))", date: fire, title: "Dein Abend",
                                   body: (recap(of: day, fire: fire, modelContext: modelContext) ?? pick(eveningLines, day: day)) + " "
                                       + DayOverview.sentence(of: tomorrow, label: "Morgen", events: allEvents, occurrences: allOccurrences, tasks: tasks)))
            }
        }

        let due: (PlannedNotification) -> Bool = { $0.date > now && $0.date < horizon }
        return (reminders.filter(due).sorted { $0.date < $1.date }.prefix(maxReminders) + daily.filter(due))
            .sorted { $0.date < $1.date }
    }

    /// Identifiers of task reminders; one task never has more than one of them.
    static let taskPrefixes = ["task_reminder_", "task_due_", "task_later_"]

    /// The one reminder of a task, used by `rescheduleAll` and `scheduleTaskReminder` alike.
    /// „In 1 Stunde" replaces the usual one while it is ahead. With a time: 30 minutes before.
    /// Without a time: 9:00 on the day, unless the morning briefing names it anyway.
    static func taskReminder(for task: DONNATask, settings: NotificationSettings, sleep: SleepWindow?, now: Date) -> PlannedNotification? {
        guard task.status == .open else { return nil }
        if let snooze = TaskLater.activeSnooze(for: task, in: settings.taskSnoozes, now: now) {
            return .init(id: "task_later_\(task.id.uuidString)", date: TaskLater.outsideSleep(snooze.fire, window: sleep),
                         title: task.title, body: "Wie gewünscht, noch einmal.", taskID: task.id)
        }
        guard let due = task.dueDate else { return nil }
        guard task.dueTimeIncluded else {
            guard settings.morning == nil, let nine = at(DateComponents(hour: 9, minute: 0), on: due) else { return nil }
            return .init(id: "task_due_\(task.id.uuidString)", date: nine, title: "Heute fällig", body: task.title, taskID: task.id)
        }
        return .init(id: "task_reminder_\(task.id.uuidString)", date: due.addingTimeInterval(-30 * 60),
                     title: "In 30 Minuten fällig", body: task.title, taskID: task.id)
    }

    /// On time, and twice more while something is open: after half an hour and after two hours.
    /// What falls on the same time comes as one notification.
    private static func mustReminders(_ occurrences: [RoutineOccurrence], now: Date) -> [PlannedNotification] {
        let cal = Calendar.current
        return Dictionary(grouping: occurrences, by: \.scheduledDate).flatMap { date, items -> [PlannedNotification] in
            let items = items.sorted { $0.title < $1.title }
            let names = items.map(\.title).formatted(.list(type: .and).locale(Locale(identifier: "de_DE")))
            return [0, 30, 120].enumerated().compactMap { index, minutes in
                let fire = date.addingTimeInterval(TimeInterval(minutes * 60))
                // The repeats only for the next days (64 pending at most), and never into the night.
                guard index == 0 || (fire < now.addingTimeInterval(48 * 3600) && cal.isDate(fire, inSameDayAs: date) && cal.component(.hour, from: fire) < 23) else { return nil }
                let hour = cal.component(.hour, from: date)
                return PlannedNotification(id: "must_\(Int(date.timeIntervalSince1970))_\(index)", date: fire,
                                           title: items.count == 1 ? names : hour < 11 ? "Morgens" : hour < 17 ? "Mittags" : "Abends",
                                           body: items.count == 1 ? (index == 0 ? "Steht jetzt an." : "Ist noch offen.") : (index == 0 ? names : "Noch offen: \(names)"),
                                           group: items.map(\.id))
            }
        }
    }

    /// Once a day from the day it is due, until it is done.
    private static func dueReminders(modelContext: ModelContext, now: Date) -> [PlannedNotification] {
        let cal = Calendar.current
        let open = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).filter { $0.status == .scheduled && $0.routine?.isActive == true && $0.kind == .due }
        return open.flatMap { occ -> [PlannedNotification] in
            let time = hasTime(occ) ? cal.dateComponents([.hour, .minute], from: occ.scheduledDate) : DateComponents(hour: 10, minute: 0)
            let first = max(cal.startOfDay(for: occ.scheduledDate), cal.startOfDay(for: now))
            return (0..<4).compactMap { offset in
                guard let day = cal.date(byAdding: .day, value: offset, to: first), let fire = at(time, on: day) else { return nil }
                return PlannedNotification(id: "due_\(dayNumber(day))_\(occ.id.uuidString)", date: fire, title: occ.title,
                                           body: cal.isDate(day, inSameDayAs: occ.scheduledDate) ? "Wäre heute dran. Morgen ist auch in Ordnung." : "Ist noch offen, wenn es heute passt.", occurrenceID: occ.id)
            }
        }
    }

    /// „Morgen: Gym. Wann passt es dir?" on the evening before, at the latest an hour before bedtime.
    private static func timeQuestions(modelContext: ModelContext, evening: DateComponents?, now: Date, horizon: Date) -> [PlannedNotification] {
        let cal = Calendar.current
        let window = ((try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []).max { $0.date < $1.date }
        var minutes = evening.map { ($0.hour ?? 19) * 60 + ($0.minute ?? 0) } ?? 19 * 60
        if let window, window.isProtected {
            let bed = cal.component(.hour, from: window.bedtime) * 60 + cal.component(.minute, from: window.bedtime)
            if bed > 17 * 60 { minutes = min(minutes, bed - 60) }
        }
        minutes = max(17 * 60, minutes)
        return ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).compactMap { occ in
            guard occ.status == .scheduled, let routine = occ.routine, routine.isActive, routine.isFlexible, !hasTime(occ), occ.scheduledDate < horizon.addingTimeInterval(86_400),
                  let before = cal.date(byAdding: .day, value: -1, to: occ.scheduledDate),
                  let fire = cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: before), fire > now, fire < horizon else { return nil }
            return PlannedNotification(id: "flexask_\(occ.id.uuidString)", date: fire, title: "Morgen: \(routine.title)", body: "Wann passt es dir?",
                                       occurrenceID: occ.id, choices: FlexibleTime.slots(for: occ, modelContext: modelContext, now: now))
        }
    }

    /// V2-S10: nobody is woken by a briefing. During the sleep hours it waits until waking time.
    static func notBeforeWaking(_ time: DateComponents, window: SleepWindow?) -> DateComponents {
        guard let window, window.isProtected else { return time }
        let cal = Calendar.current
        func minutes(_ c: DateComponents) -> Int { (c.hour ?? 0) * 60 + (c.minute ?? 0) }
        let wake = cal.dateComponents([.hour, .minute], from: window.wakeTime), bed = cal.dateComponents([.hour, .minute], from: window.bedtime)
        let isAsleep = minutes(bed) > minutes(wake)
            ? minutes(time) < minutes(wake) || minutes(time) >= minutes(bed)
            : (minutes(bed)..<minutes(wake)).contains(minutes(time))
        return isAsleep ? wake : time
    }

    // MARK: Routine follow-ups

    /// Asks how it went (never whether it was done), 10 minutes after the planned end.
    /// For every routine with a time, but not between 22:00 and 7:00; the rest is in the evening recap.
    private static func followUps(for occurrences: [RoutineOccurrence], after now: Date) -> [PlannedNotification] {
        let cal = Calendar.current
        var result: [PlannedNotification] = []
        for occ in occurrences {
            guard let routine = occ.routine else { continue }
            let fire = occ.scheduledDate.addingTimeInterval(TimeInterval((occ.minutes + 10) * 60))
            let day = cal.startOfDay(for: fire)
            guard (7..<22).contains(cal.component(.hour, from: fire)), fire > now else { continue }
            let offset = routine.title.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 997 }
            result.append(.init(id: followUpID(occ.id), date: fire, title: occ.title,
                                body: pick(followUpLines, day: day, offset: offset), occurrenceID: occ.id))
        }
        return result
    }

    static func followUpID(_ id: UUID) -> String { "routine_followup_\(id.uuidString)" }

    /// Routines without a preferred time are stored at midnight; that is not a real time.
    static func hasTime(_ occ: RoutineOccurrence) -> Bool {
        occ.routine?.preferredTimeOfDay != nil
            || occ.scheduledDate != Calendar.current.startOfDay(for: occ.scheduledDate)
    }

    // MARK: Facts

    /// As it stands now; the plan is rebuilt with every answer. nil on days without routines.
    /// What was done is counted in stars; what is open is never counted, only the next thing is named (run 3, R3-13).
    private static func recap(of day: Date, fire: Date, modelContext: ModelContext) -> String? {
        let today = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { $0.routine?.isActive == true && Calendar.current.isDate($0.scheduledDate, inSameDayAs: day) }
        guard !today.isEmpty else { return nil }
        let done = today.filter { $0.status == .completed }.count
        let open = today.filter { $0.status == .scheduled && $0.kind != .must }.sorted { $0.scheduledDate < $1.scheduledDate }
        let later = open.first { hasTime($0) && $0.scheduledDate > fire }
        let next = later.map { "„\($0.title)“ um \(FlexibleTime.clock($0.scheduledDate)) steht noch an." }
            ?? open.first.map { "„\($0.title)“ wartet im Abendrückblick." }
        // Days ahead: nothing is done yet, and that is not worth saying.
        guard done > 0 else { return open.isEmpty ? nil : next ?? "Magst du kurz auf deine Routinen schauen?" }
        let stars = done == 1 ? "Ein Stern für heute." : "\(done) Sterne für heute."
        return stars + (next.map { " " + $0 } ?? "")
    }

    // MARK: Wording (V2-S11 tone: no praise, no pressure, no exclamation marks)

    static let morningLines = [
        "Den Überblick findest du in DONNA.",
        "Schau rein, wenn du so weit bist.",
        "Dein Überblick liegt bereit.",
        "Wenn du magst, gehen wir den Tag kurz durch.",
        "Alles Weitere steht in DONNA.",
        "Der Überblick ist da, wann es dir passt.",
        "Mehr dazu in DONNA, ganz in Ruhe.",
        "Magst du kurz draufschauen?",
    ]

    static let eveningLines = [
        "Ein ruhiger Blick nach vorn.",
        "Der Tag darf langsam ausklingen.",
        "Damit du es nicht im Kopf behalten musst.",
        "Ein kurzer Ausblick zum Abend.",
        "Nur damit du Bescheid weißt.",
        "Zum Abend das Wichtigste für morgen.",
        "Ein Satz zu morgen, mehr nicht.",
        "Kurz notiert für dich.",
    ]

    static let followUpLines = [
        "Wie lief es heute?",
        "Wie war es für dich?",
        "Wie ist es gelaufen?",
        "Hat es heute in den Tag gepasst?",
        "Wie ging es dir damit?",
        "Kurzer Blick zurück: Wie war es?",
        "Wie war es heute?",
        "Magst du kurz festhalten, wie es war?",
    ]

    private static func pick(_ lines: [String], day: Date, offset: Int = 0) -> String {
        lines[(dayNumber(day) + offset) % lines.count]
    }

    // MARK: Helpers

    /// Days since the calendar's era start: consecutive, independent of daylight saving.
    private static func dayNumber(_ day: Date) -> Int {
        Calendar.current.ordinality(of: .day, in: .era, for: day) ?? 0
    }

    private static func at(_ time: DateComponents, on day: Date) -> Date? {
        Calendar.current.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day)
    }

    private static func clock(_ date: Date) -> String { clockFormatter.string(from: date) }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "HH:mm"
        return f
    }()
}
