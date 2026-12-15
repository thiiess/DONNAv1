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
    static let occurrenceKey = "occurrenceID"

    @MainActor private var container: ModelContainer?

    /// Must run in App.init: iOS may launch DONNA in the background just for a button.
    @MainActor func install(container: ModelContainer) {
        self.container = container
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: Self.category,
                actions: [
                    UNNotificationAction(identifier: Self.doneAction, title: "Erledigt"),
                    UNNotificationAction(identifier: Self.skipAction, title: "Heute nicht"),
                ],
                intentIdentifiers: []
            )
        ])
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
        default: break
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        guard let raw = response.notification.request.content.userInfo[Self.occurrenceKey] as? String,
              let id = UUID(uuidString: raw) else { return }
        await MainActor.run {
            guard let context = Self.shared.container?.mainContext else { return }
            Self.apply(action: action, occurrenceID: id, modelContext: context)
        }
    }
}
