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

/// The running conversation. Lives outside ChatView, because the Mac rebuilds that view on
/// every tab switch: an open proposal must still be there when the user comes back.
@MainActor
@Observable
final class ChatSession {
    static let shared = ChatSession()

    var orchestrator: InteractionOrchestrator?
    var isSending = false
    /// The in-flight request, so the Stopp button can cancel it.
    var sendTask: Swift.Task<Void, Never>?
}

extension Date {
    /// A start time to offer for something new on `day`: the next full hour, but never in
    /// the middle of the night.
    static func suggestedStart(on day: Date = .now, now: Date = .now) -> Date {
        let cal = Calendar.current
        let hour = cal.isDate(day, inSameDayAs: now) ? min(max(cal.component(.hour, from: now) + 1, 9), 22) : 10
        return cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
    }
}

/// Which tab is showing and what the chat is about. A singleton, because notifications,
/// sheets and the tab bar all steer it, and it must survive the rebuild on a theme change.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    var tab: AppTab = .donna
    var subject: ChatSubject?
    /// The routine entry whose notification was tapped; its question is shown first.
    var focusedOccurrence: UUID?
    /// A sentence another tab wants to start the chat with.
    var pendingText: String?

    func say(_ text: String) {
        pendingText = text
        tab = .donna
    }

    func ask(about subject: ChatSubject) {
        self.subject = subject
        tab = .donna
    }

    /// Opens the place a tapped notification is about.
    func open(notification id: String) {
        let targets: [(String, AppTab)] = [
            ("event_", .calendar), ("learn_", .calendar), ("must", .routines), ("due_", .routines), ("evening_", .donna), ("task_", .tasks),
            ("routine_", .routines), ("flexask_", .routines), ("morning_", .donna), ("weekly_", .donna),
        ]
        if let target = targets.first(where: { id.hasPrefix($0.0) })?.1 { tab = target }
    }
}
