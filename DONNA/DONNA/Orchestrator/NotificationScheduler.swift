import Foundation
import UserNotifications
import SwiftData

// MARK: - NotificationScheduler

/// Manages all UNUserNotification scheduling for tasks, routines, and sleep warnings.
/// Also keeps the app badge count in sync with unread assistant ChatMessages.
final class NotificationScheduler: @unchecked Sendable {

    static let shared = NotificationScheduler()
    private let center = UNUserNotificationCenter.current()

    private init() {}

    // MARK: - Permission

    /// Requests notification authorization on first launch (idempotent).
    func requestPermissionIfNeeded() {
        let key = "notification_permission_requested"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// Requests authorization and returns whether notifications are granted.
    /// The system only shows the prompt once; subsequent calls resolve immediately.
    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    // MARK: - Status

    func isAuthorized() async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    /// Lets the user see for themselves that notifications arrive.
    func sendTest() {
        let content = UNMutableNotificationContent()
        content.title = "DONNA"
        content.body = "Mitteilungen kommen an."
        content.sound = .default
        center.add(UNNotificationRequest(identifier: "test_notification", content: content,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
    }

    // MARK: - Weekly summary (repeating Sunday nudge)

    private static let weeklySummaryID = "weekly_summary"

    /// Schedules (or replaces) a repeating Sunday notification at the given time of day.
    /// Like the morning briefing it is only a nudge; the summary itself is built in-app.
    func scheduleWeeklySummary(at time: Date) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Wochenrückblick")
        content.body = String(localized: "Deine Woche im Überblick wartet in DONNA.")
        content.sound = .default

        let cal = Calendar.current
        var components = DateComponents()
        components.weekday = 1 // Sunday
        components.hour = cal.component(.hour, from: time)
        components.minute = cal.component(.minute, from: time)

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(identifier: Self.weeklySummaryID, content: content, trigger: trigger)
        center.removePendingNotificationRequests(withIdentifiers: [Self.weeklySummaryID])
        center.add(request, withCompletionHandler: nil)
    }

    func cancelWeeklySummary() {
        center.removePendingNotificationRequests(withIdentifiers: [Self.weeklySummaryID])
    }

    // MARK: - Central reminder sync

    private static let reminderIDsKey = "donna_reminder_ids"
    /// Repeating generic nudge from before B6; removed so it does not fire twice.
    private static let legacyMorningID = "morning_briefing"

    /// Replaces every DONNA reminder with a fresh set from `NotificationPlanner` (tasks,
    /// routines, events, morning/evening overview, routine follow-ups; next 7 days).
    /// Called on app start, after every data command and when a notification setting
    /// changes, so notifications can never drift from what is in the calendar.
    @MainActor
    func rescheduleAll(modelContext: ModelContext, now: Date = Date()) {
        // Unit tests run inside the real app: never replace the user's actual reminders.
        guard !TestEnvironment.isIsolated else { return }

        let defaults = UserDefaults.standard
        let old = defaults.stringArray(forKey: Self.reminderIDsKey) ?? []
        center.removePendingNotificationRequests(withIdentifiers: old + [Self.legacyMorningID])
        removeSettledFollowUps(modelContext: modelContext, now: now)

        let planned = NotificationPlanner.plan(
            modelContext: modelContext, settings: NotificationSettings(defaults: defaults), now: now)
        planned.forEach(post)
        defaults.set(planned.map(\.id), forKey: Self.reminderIDsKey)
        // On by default, so it cannot wait for the switch to be touched.
        if defaults.object(forKey: ProactiveMonitor.weeklySummaryEnabledKey) as? Bool ?? true {
            let time = defaults.object(forKey: ProactiveMonitor.weeklySummaryTimeKey) as? Double ?? ProactiveMonitor.defaultWeeklySummaryTime
            scheduleWeeklySummary(at: Date(timeIntervalSinceReferenceDate: time))
        }
        NotificationActionHandler.shared.registerCategories(questions: planned.filter { $0.id.hasPrefix("flexask_") })
        removeOrphans(keeping: Set(planned.map(\.id)))
        removeSettledGroups(modelContext: modelContext)
        removeStaleTaskReminders(modelContext: modelContext)
    }

    /// Schedules one planned notification with its buttons. The only place that turns a
    /// `PlannedNotification` into a request, so every path gets the same buttons.
    private func post(_ item: PlannedNotification) {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = item.body
        content.sound = .default
        if !item.group.isEmpty {
            content.categoryIdentifier = NotificationActionHandler.mustCategory
            content.userInfo = [NotificationActionHandler.groupKey: item.group.map(\.uuidString)]
        } else if let id = item.occurrenceID, item.id.hasPrefix("due_") {
            content.categoryIdentifier = NotificationActionHandler.dueCategory
            content.userInfo = [NotificationActionHandler.occurrenceKey: id.uuidString]
        } else if let id = item.occurrenceID {
            content.categoryIdentifier = item.id.hasPrefix("flexask_") ? item.id : NotificationActionHandler.category
            content.userInfo = [NotificationActionHandler.occurrenceKey: id.uuidString]
        } else if let id = item.taskID {
            content.categoryIdentifier = NotificationActionHandler.taskCategory
            content.userInfo = [NotificationActionHandler.taskKey: id.uuidString]
        }
        schedule(identifier: item.id, content: content, at: item.date)
    }

    /// A task that was completed, deleted or moved to a later day takes its shown reminder along.
    @MainActor
    private func removeStaleTaskReminders(modelContext: ModelContext) {
        let tasks = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []).map(TaskLater.TaskState.init)
        center.getDeliveredNotifications { [center] shown in
            let delivered = shown.map { (id: $0.request.identifier, date: $0.date) }
            let stale = TaskLater.staleReminders(delivered: delivered, tasks: tasks)
            center.removeDeliveredNotifications(withIdentifiers: stale)
        }
    }

    /// The stored ID list can get out of step with the system (reset settings, replaced
    /// database). Anything DONNA planned that is not in the current plan is removed.
    private func removeOrphans(keeping planned: Set<String>) {
        center.getPendingNotificationRequests { [center] requests in
            let orphans = requests.map(\.identifier).filter { id in
                !planned.contains(id) && Self.plannedPrefixes.contains { id.hasPrefix($0) }
            }
            center.removePendingNotificationRequests(withIdentifiers: orphans)
            #if DEBUG
            print("[DEBUG] NotificationScheduler: \(planned.count) planned, \(orphans.count) orphans removed")
            #endif
        }
    }

    /// Identifiers NotificationPlanner creates. `morning_briefing` (legacy) is included.
    private static let plannedPrefixes = ["task_reminder_", "task_due_", "task_later_", "routine_reminder_", "routine_followup_", "flexask_", "must_", "due_", "event_reminder_", "morning_", "evening_"]

    /// „Muss sein“: a notification whose entries are all settled goes, shown or postponed.
    @MainActor
    private func removeSettledGroups(modelContext: ModelContext) {
        let open = Set(((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).filter { $0.status == .scheduled && $0.kind != .build }.map(\.id.uuidString))
        func isSettled(_ request: UNNotificationRequest) -> Bool {
            guard ["must_", "mustlater_", "due_"].contains(where: { request.identifier.hasPrefix($0) }) else { return false }
            let info = request.content.userInfo
            let ids = info[NotificationActionHandler.groupKey] as? [String] ?? [info[NotificationActionHandler.occurrenceKey] as? String].compactMap { $0 }
            return !ids.contains(where: open.contains)
        }
        center.getPendingNotificationRequests { [center] requests in
            center.removePendingNotificationRequests(withIdentifiers: requests.filter { $0.identifier.hasPrefix("mustlater_") && isSettled($0) }.map(\.identifier))
        }
        center.getDeliveredNotifications { [center] shown in
            center.removeDeliveredNotifications(withIdentifiers: shown.map(\.request).filter(isSettled).map(\.identifier))
        }
    }

    /// „In 30 Minuten“: once more then, instead of the planned repeats.
    func remindLater(identifier: String, title: String, body: String, group: [String]) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = NotificationActionHandler.mustCategory
        content.userInfo = [NotificationActionHandler.groupKey: group]
        let stem = identifier.split(separator: "_").prefix(2).joined(separator: "_")
        center.removePendingNotificationRequests(withIdentifiers: (0...2).map { "\(stem)_\($0)" })
        center.add(UNNotificationRequest(identifier: "mustlater_" + (group.first ?? ""), content: content,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: 30 * 60, repeats: false)), withCompletionHandler: nil)
    }

    /// Clears „Wie lief es?" from the notification centre once the routine was settled in the app.
    @MainActor
    private func removeSettledFollowUps(modelContext: ModelContext, now: Date) {
        let settled = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { $0.status != .scheduled && abs($0.scheduledDate.timeIntervalSince(now)) < 2 * 24 * 3600 }
            .map { NotificationPlanner.followUpID($0.id) }
        center.removeDeliveredNotifications(withIdentifiers: settled)
    }

    // MARK: - Task reminders

    /// Same reminder, same buttons as `rescheduleAll` (`NotificationPlanner.taskReminder`).
    @MainActor
    func scheduleTaskReminder(for task: DONNATask, modelContext: ModelContext, now: Date = Date()) {
        let defaults = UserDefaults.standard
        let window = ((try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []).max { $0.date < $1.date }
        cancelTaskReminder(for: task)
        guard let item = NotificationPlanner.taskReminder(for: task, settings: NotificationSettings(defaults: defaults), sleep: window, now: now),
              item.date > now else { return }
        post(item)
    }

    func cancelTaskReminder(for task: DONNATask) {
        center.removePendingNotificationRequests(withIdentifiers: NotificationPlanner.taskPrefixes.map { $0 + task.id.uuidString })
    }

    // MARK: - Routine reminders (15 min before scheduledDate)

    func scheduleRoutineReminder(for occurrence: RoutineOccurrence) {
        guard occurrence.status == .scheduled else { return }
        let fireDate = occurrence.scheduledDate.addingTimeInterval(-15 * 60)
        guard fireDate > Date() else { return }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "Routine-Erinnerung")
        content.body = occurrence.title
        content.sound = .default

        schedule(
            identifier: routineReminderID(occurrence),
            content: content,
            at: fireDate
        )
    }

    func cancelRoutineReminder(for occurrence: RoutineOccurrence) {
        center.removePendingNotificationRequests(withIdentifiers: [routineReminderID(occurrence)])
    }

    // MARK: - Sleep warning (immediate, when an event lands inside the sleep window)

    func scheduleSleepWarning(for event: CalendarEvent, sleepWindow: SleepWindow) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Schlafwarnung")
        content.body = String(localized: "Ein geplanter Termin liegt in deinem Schlafschutzfenster.")
        content.sound = .default

        // Deliver immediately (5 s offset so the system can coalesce)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let id = "sleep_warning_\(event.id.uuidString)_\(sleepWindow.id.uuidString)"
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        center.add(request, withCompletionHandler: nil)
    }

    // MARK: - Badge count

    /// Counts unread assistant ChatMessages and updates the app badge.
    /// Call this whenever messages are inserted or marked as read.
    func updateBadgeCount(modelContext: ModelContext) {
        let descriptor = FetchDescriptor<ChatMessage>()
        let messages = (try? modelContext.fetch(descriptor)) ?? []
        let unreadCount = messages.filter { $0.role == .assistant && !$0.isRead }.count
        center.setBadgeCount(unreadCount, withCompletionHandler: nil)
    }

    // MARK: - Private helpers

    private func routineReminderID(_ occurrence: RoutineOccurrence) -> String {
        "routine_reminder_\(occurrence.id.uuidString)"
    }

    private func schedule(identifier: String, content: UNMutableNotificationContent, at date: Date) {
        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: date
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        // Replace any existing notification with the same ID
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.add(request, withCompletionHandler: nil)
    }
}
