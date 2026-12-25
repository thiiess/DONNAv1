import Foundation
import SwiftData

/// „Später" for tasks: the two buttons on a task reminder besides „Erledigt".
///
/// - „In 1 Stunde" only reminds once more. The task stays as it is, nothing is counted.
///   The time is stored next to the task's due date, so `NotificationPlanner` keeps it through
///   every `rescheduleAll`, and it lapses by itself once the task is done, moved or deleted.
/// - „Morgen" moves the task to tomorrow through CommandHandler (undo included); a set time stays.
@MainActor
enum TaskLater {
    static let laterAction = "task_later", tomorrowAction = "task_tomorrow"
    nonisolated private static let storeKey = "donna_task_later"

    // MARK: In 1 Stunde

    struct Snooze: Equatable {
        let fire: Date
        /// The due date when the button was tapped; a moved task drops the snooze.
        let due: Date?
    }

    nonisolated static func snoozes(defaults: UserDefaults = .standard) -> [UUID: Snooze] {
        let raw = defaults.dictionary(forKey: storeKey) as? [String: [Double]] ?? [:]
        return raw.reduce(into: [:]) { result, entry in
            guard let id = UUID(uuidString: entry.key), let fire = entry.value.first else { return }
            result[id] = Snooze(fire: Date(timeIntervalSinceReferenceDate: fire),
                                due: entry.value.count > 1 ? Date(timeIntervalSinceReferenceDate: entry.value[1]) : nil)
        }
    }

    /// One hour from now, or when the user wakes up if that hour falls into the sleep hours.
    /// Returns nil (and stores nothing) when the task is no longer open.
    @discardableResult
    static func remindAgain(taskID: UUID, modelContext: ModelContext, now: Date = Date(), defaults: UserDefaults = .standard) -> Date? {
        guard let task = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []).first(where: { $0.id == taskID }),
              task.status == .open else { return nil }
        let window = ((try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []).max { $0.date < $1.date }
        let fire = outsideSleep(now.addingTimeInterval(3600), window: window)
        var raw = (defaults.dictionary(forKey: storeKey) as? [String: [Double]] ?? [:]).filter { entry in
            // Old ones go, so the store never grows.
            (entry.value.first ?? 0) > now.timeIntervalSinceReferenceDate
        }
        raw[taskID.uuidString] = [fire.timeIntervalSinceReferenceDate] + (task.dueDate.map { [$0.timeIntervalSinceReferenceDate] } ?? [])
        defaults.set(raw, forKey: storeKey)
        return fire
    }

    /// The snooze that still counts for this task, if any.
    static func activeSnooze(for task: DONNATask, in snoozes: [UUID: Snooze], now: Date) -> Snooze? {
        guard task.status == .open, let snooze = snoozes[task.id], snooze.fire > now, snooze.due == task.dueDate else { return nil }
        return snooze
    }

    /// Never into the night: a time inside the protected sleep hours waits until waking time.
    static func outsideSleep(_ date: Date, window: SleepWindow?) -> Date {
        guard let window, window.isProtected else { return date }
        let cal = Calendar.current
        func minutes(_ d: Date) -> Int { cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d) }
        let bed = minutes(window.bedtime), wake = minutes(window.wakeTime), time = minutes(date)
        guard bed != wake else { return date }
        let asleep = bed > wake ? (time >= bed || time < wake) : (time >= bed && time < wake)
        guard asleep else { return date }
        let day = time >= wake ? cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: date)) ?? date : cal.startOfDay(for: date)
        return cal.date(bySettingHour: wake / 60, minute: wake % 60, second: 0, of: day) ?? date
    }

    // MARK: Morgen

    /// Tomorrow, at the same time if the task has one. A span („bis Freitag") becomes plain
    /// tomorrow. nil if the task has no date, is not open, or is due tomorrow already.
    static func tomorrowChanges(for task: DONNATask, now: Date = Date()) -> TaskChanges? {
        let cal = Calendar.current
        guard task.status == .open, let due = task.dueDate,
              let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)),
              !(cal.isDate(due, inSameDayAs: tomorrow) && task.windowStart == nil) else { return nil }
        var changes = TaskChanges()
        if task.dueTimeIncluded {
            let time = cal.dateComponents([.hour, .minute], from: due)
            changes.dueDate = .set(cal.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: tomorrow) ?? tomorrow)
        } else {
            changes.dueDate = .set(tomorrow)
        }
        if task.windowStart != nil { changes.windowStart = .clear }
        return changes
    }

    /// The button and the list both end here. Does nothing for a task that is gone or done.
    @discardableResult
    static func moveToTomorrow(taskID: UUID, modelContext: ModelContext, now: Date = Date()) -> CommandResult? {
        guard let task = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []).first(where: { $0.id == taskID }),
              let changes = tomorrowChanges(for: task, now: now) else { return nil }
        return CommandHandler(modelContext: modelContext, now: { now }).execute(.updateTask(id: taskID, changes: changes))
    }

    // MARK: Delivered reminders

    /// What `staleReminders` needs of a task; plain values, read off the main thread.
    struct TaskState: Sendable {
        let id: UUID
        let isOpen: Bool
        let due: Date?
        init(_ task: DONNATask) { id = task.id; isOpen = task.status == .open; due = task.dueDate }
    }

    /// Reminders still in the notification centre that no longer fit: the task is gone, done,
    /// or now due on a later day than the reminder was shown.
    nonisolated static func staleReminders(delivered: [(id: String, date: Date)], tasks: [TaskState]) -> [String] {
        let cal = Calendar.current
        let prefixes = ["task_reminder_", "task_due_", "task_later_"]
        let byID = Dictionary(tasks.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { a, _ in a })
        return delivered.compactMap { item in
            guard let prefix = prefixes.first(where: { item.id.hasPrefix($0) }) else { return nil }
            guard let task = byID[String(item.id.dropFirst(prefix.count))], task.isOpen else { return item.id }
            if let due = task.due, cal.startOfDay(for: due) > cal.startOfDay(for: item.date) { return item.id }
            return nil
        }
    }
}
