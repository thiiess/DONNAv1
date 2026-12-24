import Foundation
import SwiftData

/// What DONNA's own messages are about. Every kind can be switched off by the user, either
/// with a setting or by turning the same kind down three times (V2-S8).
enum HintKind: String, Codable, CaseIterable {
    case conflict, routine, series, recovery, someday, checkup
    case sport, sleep, learning, load, preparation, timing
    /// One task left from before, named once in the briefing after days away (R2-13).
    case leftover

    /// „Soll ich Hinweise zu … weglassen?"
    var topic: String {
        switch self {
        case .conflict: "Überschneidungen"
        case .routine:  "offenen Routinen"
        case .series:   "möglichen Serien"
        case .recovery: "Erholung"
        case .someday:  "Aufgaben ohne Datum"
        case .checkup:  "jährlichen Terminen"
        case .sport:    "Sport und Erholung"
        case .sleep:    "Schlaf"
        case .learning: "Lernpausen"
        case .load:     "vollen Tagen"
        case .timing:   "Uhrzeiten von Routinen"
        case .preparation: "Vorbereitung auf Prüfungen und Termine"
        case .leftover: "liegen gebliebenen Aufgaben"
        }
    }

    static let mutedPrefix = "muted_hint_"
    var mutedKey: String { Self.mutedPrefix + rawValue }
    var rejectionKey: String { "hint_rejections_" + rawValue }

    /// Setting that switches the kind off; nil = no setting of its own.
    var settingKey: String? {
        switch self {
        case .sport: "donna_science_sport"
        case .sleep: "donna_science_sleep"
        case .learning: "donna_science_learning"
        case .load: "donna_science_general"
        default: nil
        }
    }

    @MainActor
    func isWanted(modelContext: ModelContext, defaults: UserDefaults = .standard) -> Bool {
        if let settingKey, defaults.object(forKey: settingKey) as? Bool == false { return false }
        let preferences = (try? modelContext.fetch(FetchDescriptor<Preference>())) ?? []
        return !preferences.contains { $0.key == mutedKey }
    }
}

/// A button below one of DONNA's messages. The label says exactly what happens, so tapping
/// it is the consent; everything runs through CommandHandler and can be undone.
struct HintAction: Codable, Equatable {
    enum Effect: String, Codable {
        /// `value` is the same JSON a proposal carries.
        case command
        /// Sends `value` as the user's message.
        case say
        /// Opens the tab `value`.
        case open
        /// „Nein" — counts towards switching the kind off.
        case reject
        /// „Alles klar" — just closes it.
        case close
    }

    let label: String
    let effect: Effect
    var value = ""
    /// What DONNA says afterwards; nil = „<label>: erledigt."
    var done: String? = nil

    static func command(_ label: String, _ json: [String: Any], done: String? = nil) -> HintAction {
        let data = (try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])) ?? Data()
        return HintAction(label: label, effect: .command, value: String(decoding: data, as: UTF8.self), done: done)
    }
    static func reject(_ label: String) -> HintAction { HintAction(label: label, effect: .reject) }
}

struct Hint {
    /// Shown once per key within a week.
    let key: String
    let kind: HintKind
    let text: String
    let actions: [HintAction]
    /// The day and the entries it is about, for „Zeigen" and the lamp in the calendar.
    var day: Date? = nil
    var entries: [UUID] = []

    /// Where it is shown; nil = in the chat, for what is a conversation.
    var tab: AppTab? {
        switch kind {
        case .conflict, .learning, .load, .preparation: .calendar
        case .sport:   key.hasPrefix("sport_rest_") ? .routines : .calendar
        case .routine: key.hasPrefix("same_") ? .calendar : .routines
        case .series:  key.hasPrefix("habit_") ? .routines : .calendar
        case .someday, .checkup: .tasks
        case .recovery, .sleep, .timing, .leftover: nil
        }
    }
}

/// Stored with the message.
struct HintPayload: Codable {
    let kind: HintKind
    let actions: [HintAction]
    var day: Date?
    var entries: [UUID]?

    var json: String? { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } }

    init(kind: HintKind, actions: [HintAction], day: Date? = nil, entries: [UUID]? = nil) {
        self.kind = kind
        self.day = day
        self.entries = entries
        self.actions = actions
    }

    init?(message: ChatMessage, now: Date = Date()) {
        // After a few days „Heute um 18:00" would no longer mean what it says.
        guard let json = message.actionsJSON, now.timeIntervalSince(message.timestamp) < 2 * 86_400,
              let payload = try? JSONDecoder().decode(HintPayload.self, from: Data(json.utf8)) else { return nil }
        self = payload
    }
}

/// When the user gets things done: learned from completed tasks, before that from onboarding.
@MainActor
enum FocusTime {
    static let minimumTasks = 15

    /// Start of the three hours in which most tasks were completed, if they stand out.
    static func learned(modelContext: ModelContext, now: Date = Date(), calendar cal: Calendar = .current) -> Int? {
        let from = now.addingTimeInterval(-60 * 86_400)
        let hours = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? [])
            .compactMap(\.completedAt).filter { $0 > from }.map { cal.component(.hour, from: $0) }
        guard hours.count >= minimumTasks else { return nil }
        let best = (6...20).map { start in (start, hours.filter { (start..<start + 3).contains($0) }.count) }
            .max { $0.1 < $1.1 }
        guard let best, Double(best.1) / Double(hours.count) >= 0.4 else { return nil }
        return best.0
    }

    /// The weekday on which a third or more of everything gets done; nil if none stands out.
    static func learnedWeekday(modelContext: ModelContext, now: Date = Date(), calendar cal: Calendar = .current) -> Int? {
        let from = now.addingTimeInterval(-60 * 86_400)
        let days = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? [])
            .compactMap(\.completedAt).filter { $0 > from }.map { cal.component(.weekday, from: $0) }
        guard days.count >= minimumTasks, let best = Dictionary(grouping: days, by: { $0 }).max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) }),
              Double(best.value.count) / Double(days.count) >= 0.33 else { return nil }
        return best.key
    }

    /// A good moment for a task without a date: the best weekday if it comes within a week, otherwise tomorrow.
    static func nextSlot(modelContext: ModelContext, now: Date = Date()) -> Date {
        let cal = Calendar.current
        var ahead = 1
        if let weekday = learnedWeekday(modelContext: modelContext, now: now) {
            ahead = (weekday - cal.component(.weekday, from: now) + 7) % 7
            if ahead == 0 { ahead = 7 }
        }
        let day = cal.date(byAdding: .day, value: ahead, to: now) ?? now
        return cal.date(bySettingHour: startHour(modelContext: modelContext, now: now), minute: 0, second: 0, of: day) ?? day
    }

    static func startHour(modelContext: ModelContext, now: Date = Date()) -> Int {
        if let hour = learned(modelContext: modelContext, now: now) { return hour }
        let stated = ((try? modelContext.fetch(FetchDescriptor<Preference>())) ?? [])
            .first { $0.key == "productive_hours_start" }.flatMap { Int($0.value) }
        return min(max(stated ?? 10, 7), 20)
    }
}
