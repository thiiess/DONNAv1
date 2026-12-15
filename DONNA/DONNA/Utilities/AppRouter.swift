import Foundation
import Observation

enum AppTab: String, CaseIterable {
    case donna, calendar, tasks, routines, settings

    var title: String {
        switch self {
        case .calendar: return "Kalender"
        case .tasks:    return "Aufgaben"
        case .routines: return "Routinen"
        case .donna:    return "DONNA"
        case .settings: return "Einstellungen"
        }
    }

    var icon: String {
        switch self {
        case .calendar: return "calendar"
        case .tasks:    return "checkmark.circle"
        case .routines: return "arrow.clockwise"
        case .donna:    return "bubble.left.and.bubble.right"
        case .settings: return "slider.horizontal.3"
        }
    }
}

/// The entry the user wants to talk about („DONNA fragen" in a detail view).
struct ChatSubject: Equatable {
    enum Kind: String { case event, task, routine }
    let kind: Kind
    let id: UUID
    let title: String
}

/// Which tab is showing and what the chat is about. A singleton, because notifications,
/// sheets and the tab bar all steer it, and it must survive the rebuild on a theme change.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    var tab: AppTab = .donna
    var subject: ChatSubject?

    func ask(about subject: ChatSubject) {
        self.subject = subject
        tab = .donna
    }

    /// Opens the place a tapped notification is about.
    func open(notification id: String) {
        let targets: [(String, AppTab)] = [
            ("event_", .calendar), ("evening_", .calendar), ("task_", .tasks),
            ("routine_", .routines), ("morning_", .donna), ("weekly_", .donna),
        ]
        if let target = targets.first(where: { id.hasPrefix($0.0) })?.1 { tab = target }
    }
}
