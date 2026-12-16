import Foundation
import SwiftData
import UserNotifications

/// Handles the „Erledigt" / „Heute nicht" buttons on routine follow-ups and lets
/// notifications appear while DONNA is in the foreground. Both buttons are the user's
/// explicit choice, so they run through CommandHandler directly (undo included).
final class NotificationActionHandler: NSObject, UNUserNotificationCenterDelegate {

    @MainActor static let shared = NotificationActionHandler()

    static let category = "routine_followup"
    static let doneAction = "routine_done"
    static let skipAction = "routine_skip"
    static let slotPrefix = "slot_"
    static let occurrenceKey = "occurrenceID"
    static let taskCategory = "task_reminder"
    static let taskKey = "taskID"

    @MainActor private var container: ModelContainer?

    /// Must run in App.init: iOS may launch DONNA in the background just for a button.
    @MainActor func install(container: ModelContainer) {
        self.container = container
        LearnControl.onFinish = { id, minutes in
            let context = container.mainContext
            guard ((try? context.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).first(where: { $0.id == id })?.status == .scheduled else { return }
            _ = CommandHandler(modelContext: context).execute(.completeOccurrence(id: id, minutes: minutes))
        }
        UNUserNotificationCenter.current().delegate = self
        registerCategories(questions: [])
    }

    /// Each evening question has its own buttons, with the times that were free when it was planned.
    @MainActor func registerCategories(questions: [PlannedNotification]) {
        guard !TestEnvironment.isRunningTests else { return }
        let asked = questions.map { question in
            UNNotificationCategory(
                identifier: question.id,
                actions: question.choices.map { UNNotificationAction(identifier: Self.slotPrefix + String(Int($0.timeIntervalSince1970)), title: FlexibleTime.clock($0)) }
                    + [UNNotificationAction(identifier: Self.skipAction, title: "Morgen nicht")],
                intentIdentifiers: []
            )
        }
        UNUserNotificationCenter.current().setNotificationCategories(Set(asked + [
            UNNotificationCategory(
                identifier: Self.category,
                actions: [
                    UNNotificationAction(identifier: Self.doneAction, title: "Erledigt"),
                    UNNotificationAction(identifier: Self.skipAction, title: "Heute nicht"),
                ],
                intentIdentifiers: []
            ),
            UNNotificationCategory(
                identifier: Self.taskCategory,
                actions: [UNNotificationAction(identifier: Self.doneAction, title: "Erledigt")],
                intentIdentifiers: []
            ),
        ] + LearnControl.categories))
    }

    /// Ignores occurrences that were already settled in the app in the meantime.
    @MainActor
    static func apply(action: String, occurrenceID: UUID, modelContext: ModelContext) {
        let all = (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []
        guard all.first(where: { $0.id == occurrenceID })?.status == .scheduled else { return }
        let handler = CommandHandler(modelContext: modelContext)
        switch action {
        case doneAction: _ = handler.execute(.completeOccurrence(id: occurrenceID))
        case skipAction: _ = handler.execute(.skipOccurrence(id: occurrenceID, reason: nil))
        case let slot where slot.hasPrefix(slotPrefix):
            guard let seconds = TimeInterval(slot.dropFirst(slotPrefix.count)) else { return }
            _ = handler.execute(.rescheduleOccurrence(id: occurrenceID, newDate: Date(timeIntervalSince1970: seconds)))
        default: break
        }
    }

    @MainActor
    static func completeTask(_ id: UUID, modelContext: ModelContext) {
        let all = (try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []
        guard all.first(where: { $0.id == id })?.status == .open else { return }
        _ = CommandHandler(modelContext: modelContext).execute(.completeTask(id: id))
    }

    // With completion handlers on purpose: the async variants finish on a background thread,
    // and iOS ends the app for that as soon as a notification is tapped.

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.actionIdentifier
        let identifier = response.notification.request.identifier
        let info = response.notification.request.content.userInfo
        let occurrence = (info[Self.occurrenceKey] as? String).flatMap { UUID(uuidString: $0) }
        let task = (info[Self.taskKey] as? String).flatMap { UUID(uuidString: $0) }
        if let entry = (info[LearnControl.entryKey] as? String).flatMap({ UUID(uuidString: $0) }), let change = LearnControl.change(for: action) {
            Swift.Task { @MainActor in
                await LearnControl.apply(change, to: entry)
                completionHandler()
            }
            return
        }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { Self.handle(action: action, identifier: identifier, occurrence: occurrence, task: task) }
            completionHandler()
        }
    }

    @MainActor
    static func handle(action: String, identifier: String, occurrence: UUID?, task: UUID?) {
        if action == UNNotificationDefaultActionIdentifier {
            AppRouter.shared.focusedOccurrence = occurrence
            AppRouter.shared.open(notification: identifier)
            return
        }
        guard let context = shared.container?.mainContext else { return }
        if let occurrence { apply(action: action, occurrenceID: occurrence, modelContext: context) }
        if let task, action == doneAction { completeTask(task, modelContext: context) }
    }
}
