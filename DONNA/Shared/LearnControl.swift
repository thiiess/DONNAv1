import AppIntents
import Foundation
import UserNotifications
#if os(iOS)
import ActivityKit

/// The running learning block on the lock screen and in the Dynamic Island.
struct LearnAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var start: Date
        var end: Date
        var isPaused: Bool
        /// Since when: learning or the break.
        var since: Date
        /// Next break, end of the break, or end of the block.
        var until: Date
        var isLastPart: Bool

        init(_ s: LearnSession) {
            title = s.title
            start = s.start
            end = s.end
            isPaused = s.isPaused
            since = s.isPaused ? s.pauses.last!.start : s.focusStart
            until = s.isPaused ? s.pauseUntil ?? s.end : s.breaks.first ?? s.end
            isLastPart = !s.isPaused && s.breaks.isEmpty
        }
    }
    var entryID: UUID
    var accentHex: String
}
#endif

/// Pausing and going on, from wherever it is tapped. Everything it needs is in the app group.
enum LearnControl {
    static let breakCategory = "learn_break", pauseCategory = "learn_pause", entryKey = "learnID"
    static let pauseAction = "learn_do_pause", laterAction = "learn_later", resumeAction = "learn_resume", longerAction = "learn_longer", finishAction = "learn_finish"
    static let prefix = "learn_"
    /// Demo and tests: no notifications, no Live Activity.
    nonisolated(unsafe) static var isSilent = false
    /// Set by the app: checks off the routine behind the block, with the minutes really learned.
    nonisolated(unsafe) static var onFinish: (@MainActor (UUID, Int) -> Void)?

    static func change(for action: String) -> LearnSession.Change? {
        [pauseAction: .pause, laterAction: .later, resumeAction: .resume, longerAction: .longer, finishAction: .finish][action]
    }

    static func apply(_ change: LearnSession.Change, to id: UUID, now: Date = Date()) async {
        var all = LearnStore.load()
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].apply(change, at: now)
        LearnStore.save(all)
        if change == .finish, let finished = all[index].finishedAt {
            let minutes = all[index].focusMinutes(until: finished)
            await MainActor.run { onFinish?(id, minutes) }
            all = LearnStore.load()
        }
        await announce(all, now: now)
    }

    // MARK: Notifications

    struct Planned: Equatable { let id: String; let date: Date; let title: String; let body: String; let category: String; let entry: UUID }

    static func notifications(for sessions: [LearnSession], now: Date) -> [Planned] {
        sessions.flatMap { s -> [Planned] in
            guard s.end > now, s.finishedAt == nil else { return [] }
            if s.isPaused {
                guard let until = s.pauseUntil, until > now, until < s.end else { return [] }
                return [Planned(id: "learn_pause_\(s.id.uuidString)", date: until, title: "Pause vorbei?",
                                body: "Weiter mit „\(s.title)“, wenn du so weit bist.", category: pauseCategory, entry: s.id)]
            }
            return s.breaks.filter { $0 > now }.prefix(3).enumerated().map { index, date in
                Planned(id: "learn_break_\(index)_\(s.id.uuidString)", date: date, title: "Zeit für eine Pause",
                        body: "90 Minuten „\(s.title)“ sind um.", category: breakCategory, entry: s.id)
            }
        }
    }

    static func announce(_ sessions: [LearnSession], now: Date) async {
        guard !isSilent else { return }
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        // Answered ones need not stay on the lock screen.
        let shown = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(prefix) }
        center.removeDeliveredNotifications(withIdentifiers: shown)
        for item in notifications(for: sessions, now: now) {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.categoryIdentifier = item.category
            content.userInfo = [entryKey: item.entry.uuidString]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, item.date.timeIntervalSince(now)), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
        }
        #if os(iOS)
        await show(sessions, now: now)
        #endif
    }

    static var categories: [UNNotificationCategory] {
        [UNNotificationCategory(identifier: breakCategory, actions: [
            UNNotificationAction(identifier: pauseAction, title: "Pause machen"), UNNotificationAction(identifier: laterAction, title: "In 15 Minuten"),
            UNNotificationAction(identifier: finishAction, title: "Fertig für heute"),
        ], intentIdentifiers: []),
         UNNotificationCategory(identifier: pauseCategory, actions: [
            UNNotificationAction(identifier: resumeAction, title: "Weiter"), UNNotificationAction(identifier: longerAction, title: "Noch 10 Minuten"),
            UNNotificationAction(identifier: finishAction, title: "Fertig für heute"),
         ], intentIdentifiers: [])]
    }

    // MARK: Live Activity

    #if os(iOS)
    /// The block going on now, otherwise the next one within twelve hours; iOS starts that by itself.
    private static func show(_ sessions: [LearnSession], now: Date) async {
        let wanted = ActivityAuthorizationInfo().areActivitiesEnabled && (UserDefaults.standard.object(forKey: "donna_live_activity") as? Bool ?? true)
            ? sessions.filter { $0.finishedAt == nil && $0.end > now && $0.start < now.addingTimeInterval(12 * 3600) }.min { $0.start < $1.start } : nil
        var isShown = false
        for activity in Activity<LearnAttributes>.activities {
            let old = activity.content.state
            guard let wanted, activity.attributes.entryID == wanted.id, !isShown,
                  // Planned for another time: it has to be asked for again.
                  now >= wanted.start ? old.start <= now : old.start == wanted.start else {
                await activity.end(nil, dismissalPolicy: .immediate)
                continue
            }
            isShown = true
            let state = LearnAttributes.ContentState(wanted)
            if state != old { await activity.update(ActivityContent(state: state, staleDate: state.until)) }
        }
        guard let wanted, !isShown else { return }
        let state = LearnAttributes.ContentState(wanted)
        let content = ActivityContent(state: state, staleDate: state.until)
        let attributes = LearnAttributes(entryID: wanted.id, accentHex: wanted.accentHex)
        do {
            if wanted.start <= now {
                _ = try Activity.request(attributes: attributes, content: content)
            } else {
                _ = try Activity.request(attributes: attributes, content: content, pushType: nil, style: .standard,
                                         alertConfiguration: AlertConfiguration(title: "\(wanted.title)", body: "Bis \(DayPlan.clock(wanted.end)) Uhr.", sound: .default),
                                         start: wanted.start)
            }
        } catch {
            #if DEBUG
            print("[DEBUG] LearnControl: \(error)")
            #endif
        }
    }
    #endif
}

#if os(iOS)
/// The button on the lock screen. Runs in the app without opening it.
struct LearnPauseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause oder weiter"
    static let isDiscoverable = false

    @Parameter(title: "Eintrag") var entryID: String
    @Parameter(title: "Pause") var pause: Bool

    init() {}
    init(entryID: UUID, pause: Bool) {
        self.entryID = entryID.uuidString
        self.pause = pause
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: entryID) { await LearnControl.apply(pause ? .pause : .resume, to: id) }
        return .result()
    }
}

/// „Fertig" on the lock screen.
struct LearnFinishIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Fertig für heute"
    static let isDiscoverable = false

    @Parameter(title: "Eintrag") var entryID: String

    init() {}
    init(entryID: UUID) { self.entryID = entryID.uuidString }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: entryID) { await LearnControl.apply(.finish, to: id) }
        return .result()
    }
}
#endif
