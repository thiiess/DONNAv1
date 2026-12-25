import Foundation
import SwiftData

// MARK: - State

/// Where the check-in currently stands. Persisted, because the chat view (and with it the
/// orchestrator) is rebuilt on every tab switch.
struct CheckInState: Codable, Equatable {
    enum Step: String, Codable { case helped, obstacle, adjust, remember }
    enum Reason: String, Codable { case time, length, frequency, energy, forgot, other }

    var step: Step
    /// Routines still to talk about; the first one is the current one.
    var queue: [UUID]
    var reason: Reason = .other
    var savedAt: Date = Date()
    /// What the user said about the current routine, and the suggestion they picked.
    var obstacle: String? = nil
    var picked: String? = nil
    /// Collected during the conversation, stored only if the user agrees at the end (B5).
    var notes: [MemoryNote] = []

    private static let storeKey = "donna_checkin_state"

    static func load(now: Date = Date()) -> CheckInState? {
        guard let data = UserDefaults.standard.data(forKey: storeKey),
              let state = try? JSONDecoder().decode(CheckInState.self, from: data),
              now.timeIntervalSince(state.savedAt) < 24 * 3600 else { return nil }
        return state
    }

    static func save(_ state: CheckInState?) {
        UserDefaults.standard.set(state.flatMap { try? JSONEncoder().encode($0) }, forKey: storeKey)
    }
}

// MARK: - Weekly check-in (B4)

/// The weekly review as a short conversation, after Bloom's check-ins (CHI '26):
/// look at the week → what helped → what got in the way → one concrete adjustment → consent.
///
/// Fixed steps, but never a trap: „Ein andermal" always ends it, and a message that is
/// clearly about something else leaves the check-in and is processed normally.
/// Runs entirely on-device — it names routines, which Gemini must not see.
@MainActor
enum WeeklyCheckIn {

    struct Reply {
        var text: String
        var quickReplies: [String] = []
        /// Set when the user picked an adjustment; goes through the normal proposal card.
        var proposalJSON: String? = nil
        /// nil = the check-in is over.
        var state: CheckInState? = nil
        /// Set once the user agreed that DONNA may remember these.
        var notesToSave: [MemoryNote] = []
    }

    struct Adjustment: Equatable {
        let label: String
        var hour: Int? = nil
        var minute: Int? = nil
        var duration: Int? = nil
        var frequency: RoutineFrequency? = nil
    }

    static let startLabel = "Check-in starten"
    static let laterLabel = "Ein andermal"
    static let keepLabel  = "So lassen"
    static let rememberLabel = "Merken"
    static let forgetLabel = "Nicht merken"
    static let maxRoutines = 2

    // MARK: Entry and exit

    static func isStart(_ text: String) -> Bool {
        let t = normalized(text)
        // „wochenrückblick", „können wir die woche durchgehen" (run 3, R3-16).
        return t.count <= 40 && (t.contains("check-in") || t.contains("checkin") || t.contains("check in")
            || t.firstMatch(of: /^(mein\w*\s+|den\s+)?wochen(rückblick|review|check)$/) != nil
            || t.firstMatch(of: /\b(die|meine|diese|letzte)\s+woche\s+(kurz\s+)?(durchgehen|besprechen|anschauen|ansehen|reflektieren)\b/) != nil)
    }

    /// „Ja" right after the weekly summary, which ends by offering the check-in.
    static func isYes(_ text: String) -> Bool {
        ["ja", "ja gern", "ja gerne", "gern", "gerne", "ok", "okay", "klar", "jo", "jau", "ja bitte", "ja, kurz", "ja kurz", "kurz"].contains(normalized(text))
    }

    static func isNo(_ text: String) -> Bool { ["nein", "nö", "nee", "nein danke"].contains(normalized(text)) }

    static func isLater(_ text: String) -> Bool {
        let t = normalized(text)
        return ["später", "passen", "stopp", "stop", "abbrechen", "passen, später"].contains(t)
            || ["ein andermal", "nicht jetzt", "keine lust", "lieber später"].contains { t.contains($0) }
    }

    /// After this long without an answer the check-in is over.
    static let idleLimit: TimeInterval = 6 * 3600

    /// Being ill right now („bin krank", „ich werd krank", „liege flach"). „ich war krank" stays an
    /// answer to „Was kam dazwischen?".
    static func isIllNow(_ text: String) -> Bool {
        let t = normalized(text)
        return t.firstMatch(of: /\b(bin|werd|werde|wird|immer\s+noch|noch\s+immer|total|richtig|ziemlich)\s+(\w+\s+)?krank\b|\bkrank\s+geworden\b|\bliege?\s+(\w+\s+)?flach\b|\bhab\w*\s+(fieber|grippe|corona|migräne)\b|\bkrankgeschrieben\b/) != nil
            && t.firstMatch(of: /\b(war|warst|gewesen)\b/) == nil
    }

    /// Clearly a different request: the check-in steps aside instead of swallowing it.
    static func isUnrelated(_ text: String) -> Bool {
        let t = normalized(text, keepQuestionMark: true)
        if isIllNow(text) { return true }
        if t.hasSuffix("?") || MemoryNote.isQuestion(text) || OverviewAnswers.detect(text) != nil || AppHelpAnswers.detect(text) != nil { return true }
        let starts = ["termin ", "neuer termin", "aufgabe ", "neue aufgabe", "neue routine", "trag", "erstell",
                      "leg ", "lösch", "erinner", "verschieb", "plane ", "jeden "]
        return starts.contains { t.hasPrefix($0) }
    }

    // MARK: Steps

    static func start(modelContext: ModelContext, now: Date = Date()) -> Reply {
        let stats = weekStats(modelContext: modelContext, now: now)
        guard !stats.isEmpty else {
            return Reply(text: "In den letzten sieben Tagen waren keine Routinen geplant, auf die wir schauen könnten. Wenn du etwas Neues planen möchtest, schreib es mir einfach.")
        }
        // Memory (B5): only the previous check-in, not the whole history.
        let recent = MemoryNote.all(in: modelContext).filter { $0.kind != .fact && now.timeIntervalSince($0.date) < 35 * 24 * 3600 }
        let changed = Set(recent.filter(\.changed).compactMap(\.routineID))
        let list = stats.prefix(4).map { stat in
            (stat.done == 0 ? "\(stat.routine.title) noch nicht" : "\(stat.routine.title) \(stat.done)-mal") + (changed.contains(stat.routine.id) ? " (zuletzt angepasst)" : "")
        }.joined(separator: ", ")
        let helped = recent.first { $0.kind == .helped }.map { " Beim letzten Mal hat dir geholfen: \($0.answer)." } ?? ""
        let question = helped.isEmpty ? "Was hat dir geholfen?" : "Was hat dir diesmal geholfen?"
        let queue = stats.filter { $0.total >= 2 && Double($0.done) / Double($0.total) < 0.7 }
            .sorted { Double($0.done) / Double($0.total) < Double($1.done) / Double($1.total) }
            .prefix(maxRoutines).map(\.routine.id)
        let state = CheckInState(step: .helped, queue: Array(queue), savedAt: now)
        return Reply(text: "Schauen wir kurz auf die letzten sieben Tage: \(list).\(helped) \(question)",
                     quickReplies: quickReplies(for: state, modelContext: modelContext, now: now), state: state)
    }

    static func answer(_ text: String, state: CheckInState, modelContext: ModelContext, now: Date = Date()) -> Reply {
        if isLater(text) {
            return Reply(text: "Alles klar, wir lassen es für heute. Mit „Check-in“ kannst du jederzeit wieder einsteigen.")
        }
        switch state.step {
        case .helped:
            var new = state
            let unsure = ["weiß nicht", "weiss nicht", "keine ahnung", "nichts", "gar nichts"].contains(normalized(text))
            if !unsure && !isNo(text) {
                let answer = quoted(text)
                new.notes.append(MemoryNote(kind: .helped, answer: answer, text: "Geholfen hat: \(answer)", date: now))
            }
            return askObstacle(new, lead: "Danke.", modelContext: modelContext, now: now)

        case .obstacle:
            let t = normalized(text)
            if isNo(text) || ["passt so", "nichts", "alles gut", "so lassen"].contains(t) {
                return next(state, lead: "Gut, dann bleibt es so.", modelContext: modelContext, now: now)
            }
            guard let routine = current(state, modelContext) else {
                return next(state, lead: "", modelContext: modelContext, now: now)
            }
            var new = state
            new.step = .adjust
            new.reason = reason(in: t)
            new.obstacle = quoted(text)
            new.savedAt = now
            // „18 Uhr wäre besser" already contains the answer to the next question.
            if let typed = typedAdjustment(t, routine: routine) { return proposal(typed, routine: routine, state: new) }
            return Reply(text: "Verstehe. Was davon würde es leichter machen? Du kannst mir auch eine andere Uhrzeit oder Dauer schreiben.",
                         quickReplies: quickReplies(for: new, modelContext: modelContext, now: now), state: new)

        case .adjust:
            let t = normalized(text)
            if isNo(text) || [normalized(keepLabel), "passt so", "nichts", "nichts davon"].contains(t) {
                return next(state, lead: "Gut, dann bleibt es so.", modelContext: modelContext, now: now)
            }
            guard let routine = current(state, modelContext) else {
                return next(state, lead: "", modelContext: modelContext, now: now)
            }
            let options = adjustments(for: routine, reason: state.reason, modelContext: modelContext, now: now)
            if let picked = options.first(where: { normalized($0.label) == t }) ?? typedAdjustment(t, routine: routine) {
                return proposal(picked, routine: routine, state: state)
            }
            return Reply(text: "Das konnte ich nicht zuordnen. Such dir eine der Möglichkeiten aus oder schreib eine Uhrzeit, zum Beispiel „18:30“.",
                         quickReplies: quickReplies(for: state, modelContext: modelContext, now: now), state: state)

        case .remember:
            guard isYes(text) || normalized(text) == normalized(rememberLabel) else {
                return Reply(text: "Gut, ich merke mir davon nichts.")
            }
            return Reply(text: "Gemerkt. In den Einstellungen unter „Was DONNA weiß“ kannst du es ansehen und löschen.",
                         notesToSave: state.notes)
        }
    }

    /// Called once the user confirmed or declined the proposal card.
    static func afterProposal(accepted: Bool, state: CheckInState, modelContext: ModelContext, now: Date = Date()) -> Reply {
        next(state, changed: accepted, lead: accepted ? "" : "Gut, dann bleibt es so.", modelContext: modelContext, now: now)
    }

    static func quickReplies(for state: CheckInState, modelContext: ModelContext, now: Date = Date()) -> [String] {
        switch state.step {
        case .helped:
            // What helped before comes first, if it fits on a button.
            let known = MemoryNote.all(in: modelContext).first { $0.kind == .helped && $0.answer.count <= 30 }?.answer
            let standard = ["Feste Zeiten", "Weniger vorgehabt"]
            let first = known.map { k in standard.contains { normalized($0) == normalized(k) } ? [] : [k] } ?? []
            return first + standard + ["Weiß nicht", laterLabel]
        case .obstacle:
            let usual = ["Falsche Uhrzeit", "Zu lang", "Zu oft", "Keine Kraft", "Vergessen"]
            let given = weekStats(modelContext: modelContext, now: now).first { $0.routine.id == state.queue.first }?.reasons.map(\.reason) ?? []
            return given + usual.filter { !given.contains($0) } + ["Passt so", laterLabel]
        case .adjust:
            guard let routine = current(state, modelContext) else { return [laterLabel] }
            return adjustments(for: routine, reason: state.reason, modelContext: modelContext, now: now).map(\.label)
                + [keepLabel, laterLabel]
        case .remember:
            return [rememberLabel, forgetLabel]
        }
    }

    // MARK: Transitions

    private static func next(_ state: CheckInState, changed: Bool = false, lead: String, modelContext: ModelContext, now: Date) -> Reply {
        var new = state
        if let obstacle = state.obstacle, let routine = current(state, modelContext) {
            // Describes the routine as it is now: the user may have edited the proposal.
            let outcome = changed ? "Jetzt \(describe(routine))" : "Nichts geändert"
            new.notes.append(MemoryNote(kind: .routine, answer: obstacle, text: "\(routine.title): \(obstacle). \(outcome).",
                                        date: now, routineID: routine.id, changed: changed,
                                        declined: changed ? nil : state.picked))
        }
        new.obstacle = nil
        new.picked = nil
        if !new.queue.isEmpty { new.queue.removeFirst() }
        return askObstacle(new, lead: lead, modelContext: modelContext, now: now)
    }

    private static func askObstacle(_ state: CheckInState, lead: String, modelContext: ModelContext, now: Date) -> Reply {
        let stats = weekStats(modelContext: modelContext, now: now)
        // A routine may have been deleted since the check-in started.
        var new = state
        new.queue = state.queue.filter { id in stats.contains { $0.routine.id == id } }
        func joined(_ text: String) -> String { lead.isEmpty ? text : lead + " " + text }

        guard let id = new.queue.first, let stat = stats.first(where: { $0.routine.id == id }) else {
            let closing = state.step == .helped ? "Ich sehe nichts, was wir anpassen müssten." : "Das war es schon."
            let text = joined(closing + " " + outlook(modelContext: modelContext, now: now))
            guard !new.notes.isEmpty else { return Reply(text: text) }
            new.step = .remember
            new.savedAt = now
            let recap = new.notes.map { "• \($0.text)" }.joined(separator: "\n")
            return Reply(text: text + "\nSoll ich mir das fürs nächste Mal merken?\n" + recap,
                         quickReplies: quickReplies(for: new, modelContext: modelContext, now: now), state: new)
        }
        new.step = .obstacle
        new.savedAt = now
        // What was tapped in the evenings.
        // Reasons are named, never counted, and nothing says how often it was planned (run 3, Step 2).
        let given = stat.reasons.map(\.reason)
        let noted = given.isEmpty ? "" : " Notiert hast du: \(given.joined(separator: ", "))."
        return Reply(text: joined("\(stat.routine.title) \(stat.done == 0 ? "kam diese Woche nicht dazu" : stat.done == 1 ? "war diese Woche einmal dran" : "war diese Woche \(stat.done)-mal dran").\(noted) Was kam \(noted.isEmpty ? "dazwischen" : "vor allem dazwischen")?"),
                     quickReplies: quickReplies(for: new, modelContext: modelContext, now: now), state: new)
    }

    /// The change as a command.
    static func json(_ a: Adjustment, routine: Routine) -> [String: Any] {
        let cal = Calendar.current
        var json: [String: Any] = [
            "type": "updateRoutine",
            "routineID": routine.id.uuidString,
            "routineTitle": routine.title,
            "durationMinutes": a.duration ?? routine.durationMinutes,
        ]
        if let h = a.hour ?? routine.preferredTimeOfDay.map({ cal.component(.hour, from: $0) }) {
            json["preferredTimeHour"] = h
            json["preferredTimeMinute"] = a.hour != nil
                ? (a.minute ?? 0)
                : routine.preferredTimeOfDay.map { cal.component(.minute, from: $0) } ?? 0
        }
        if let frequency = a.frequency { json["frequency"] = frequency.rawValue }
        return json
    }

    private static func proposal(_ a: Adjustment, routine: Routine, state: CheckInState) -> Reply {
        let cal = Calendar.current
        var state = state
        state.picked = a.label
        let json = Self.json(a, routine: routine)

        let change: String
        if let h = a.hour {
            change = "künftig um \(clock(h, a.minute ?? 0)) Uhr"
        } else if let d = a.duration {
            change = "künftig \(d) Minuten"
        } else {
            change = a.frequency == .weekdays ? "künftig nur werktags" : "künftig einmal pro Woche"
        }
        let data = (try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])) ?? Data()
        return Reply(text: "\(routine.title) \(change). Soll ich das so ändern?",
                     proposalJSON: String(decoding: data, as: UTF8.self), state: state)
    }

    // MARK: Adjustments

    /// At most three ideas, the ones that match the reason first.
    static func adjustments(for routine: Routine, reason: CheckInState.Reason, modelContext: ModelContext, now: Date = Date()) -> [Adjustment] {
        let times = timeOptions(for: routine, modelContext: modelContext, now: now)
        var shorter: [Adjustment] = []
        let half = max(5, Int((Double(routine.durationMinutes) / 2 / 5).rounded()) * 5)
        if half < routine.durationMinutes { shorter = [Adjustment(label: "Nur \(half) Minuten", duration: half)] }
        let rarer: [Adjustment]
        switch routine.frequency {
        case .daily:    rarer = [Adjustment(label: "Nur werktags", frequency: .weekdays), Adjustment(label: "Einmal pro Woche", frequency: .weekly)]
        case .weekdays: rarer = [Adjustment(label: "Einmal pro Woche", frequency: .weekly)]
        default:        rarer = []
        }
        let ordered: [Adjustment]
        switch reason {
        case .time, .forgot: ordered = times + shorter
        case .length:        ordered = shorter + rarer.prefix(1) + times
        case .frequency:     ordered = rarer + shorter
        case .energy:        ordered = shorter + rarer.prefix(1) + times.prefix(1)
        case .other:         ordered = times.prefix(1) + shorter + rarer.prefix(1)
        }
        // Ideas the user turned down in the last 60 days step back, unless nothing else is left.
        let declined = Set(MemoryNote.all(in: modelContext)
            .filter { $0.routineID == routine.id && now.timeIntervalSince($0.date) < 60 * 24 * 3600 }
            .compactMap(\.declined).map { normalized($0) })
        let fresh = ordered.filter { !declined.contains(normalized($0.label)) }
        return Array((fresh.isEmpty ? ordered : fresh).prefix(3))
    }

    /// Two times near the current one, preferring those that clash least with the next 7 days.
    private static func timeOptions(for routine: Routine, modelContext: ModelContext, now: Date) -> [Adjustment] {
        let cal = Calendar.current
        let length = routine.durationMinutes
        let candidates: [Int]   // minutes since midnight
        if let preferred = routine.preferredTimeOfDay {
            let base = cal.component(.hour, from: preferred) * 60 + cal.component(.minute, from: preferred)
            candidates = [-120, 120, -60, 60, -180, 180].map { base + $0 }
        } else {
            candidates = [18, 9, 12, 20].map { $0 * 60 }
        }
        let horizon = cal.date(byAdding: .day, value: 7, to: now) ?? now
        let busy = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events)
            .filter { $0.startTime > now && $0.startTime < horizon && !$0.isAnnual && !$0.spansWholeDay }
            .map { event -> (Int, Int) in
                let s = cal.component(.hour, from: event.startTime) * 60 + cal.component(.minute, from: event.startTime)
                return (s, s + Int(event.endTime.timeIntervalSince(event.startTime) / 60))
            }
        return candidates.enumerated()
            .filter { $0.element >= 7 * 60 && $0.element + length <= 22 * 60 }
            .map { candidate -> (order: Int, start: Int, clashes: Int) in
                let start = candidate.element
                return (candidate.offset, start, busy.filter { $0.0 < start + length && start < $0.1 }.count)
            }
            .sorted { ($0.clashes, $0.order) < ($1.clashes, $1.order) }
            .prefix(2)
            .sorted { $0.start < $1.start }
            .map { Adjustment(label: "Um \(clock($0.start / 60, $0.start % 60))", hour: $0.start / 60, minute: $0.start % 60) }
    }

    /// „lieber 18:30", „um 18 Uhr", „20 Minuten"
    static func typedAdjustment(_ text: String, routine: Routine) -> Adjustment? {
        if let m = text.firstMatch(of: /\b([01]?\d|2[0-3])(?:[:.]([0-5]\d)(?:\s*uhr)?|\s*uhr(?:\s*([0-5]\d))?)(?!\d)/), let h = Int(m.1) {
            return Adjustment(label: text, hour: h, minute: (m.2 ?? m.3).flatMap { Int($0) } ?? 0)
        }
        if let m = text.firstMatch(of: /\b(\d{1,3})\s*min/), let d = Int(m.1), (5...480).contains(d), d != routine.durationMinutes {
            return Adjustment(label: text, duration: d)
        }
        return nil
    }

    static func reason(in text: String) -> CheckInState.Reason {
        let t = text.lowercased()
        let words: [(CheckInState.Reason, [String])] = [
            (.forgot, ["vergess", "nicht dran gedacht", "nicht daran gedacht"]),
            (.energy, ["kraft", "müde", "erschöpf", "energie", "krank", "motivation", "stress"]),
            (.length, ["zu lang", "dauert", "kürzer"]),
            (.frequency, ["zu oft", "seltener", "zu viel", "zu häufig", "jeden tag"]),
            (.time, ["uhrzeit", "zeitpunkt", "früh", "spät", "dazwischen", "morgens", "abends", "keine zeit", "arbeit", "uni"]),
        ]
        return words.first { $0.1.contains { t.contains($0) } }?.0 ?? .other
    }

    // MARK: Facts

    struct Stat { let routine: Routine; let done: Int; let total: Int; var reasons: [(reason: String, count: Int)] = [] }

    static func weekStats(modelContext: ModelContext, now: Date) -> [Stat] {
        let from = Calendar.current.date(byAdding: .day, value: -7, to: now) ?? now
        let occurrences = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { $0.routine?.isActive == true && $0.kind == .build && $0.scheduledDate > from && $0.scheduledDate <= now }
        return Dictionary(grouping: occurrences) { $0.routine!.id }.values
            .map { group in Stat(routine: group[0].routine!, done: group.filter { $0.status == .completed }.count, total: group.count, reasons: SkipReason.counted(group)) }
            .sorted { $0.total != $1.total ? $0.total > $1.total : $0.routine.title < $1.routine.title }
    }

    private static func outlook(modelContext: ModelContext, now: Date) -> String {
        let horizon = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now
        let count = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events)
            .filter { $0.startTime > now && $0.startTime < horizon && !$0.isAnnual && !$0.spansWholeDay }.count
        switch count {
        case 0:  return "In den nächsten sieben Tagen stehen keine Termine an."
        case 1:  return "In den nächsten sieben Tagen steht ein Termin an."
        default: return "In den nächsten sieben Tagen stehen \(count) Termine an."
        }
    }

    // MARK: Helpers

    /// The user's words without closing punctuation, short enough for a list.
    private static func quoted(_ text: String) -> String {
        String(text.trimmingCharacters(in: CharacterSet(charactersIn: " .!?\n")).prefix(120))
    }

    private static func describe(_ routine: Routine) -> String {
        let cal = Calendar.current
        let time = routine.preferredTimeOfDay.map { clock(cal.component(.hour, from: $0), cal.component(.minute, from: $0)) + " Uhr, " } ?? ""
        let frequency = switch routine.frequency {
        case .daily: ", täglich"
        case .weekdays: ", werktags"
        case .weekly: ", einmal pro Woche"
        case .custom: ""
        }
        return "\(time)\(routine.durationMinutes) Minuten\(frequency)"
    }

    private static func current(_ state: CheckInState, _ context: ModelContext) -> Routine? {
        guard let id = state.queue.first else { return nil }
        return ((try? context.fetch(FetchDescriptor<Routine>())) ?? []).first { $0.id == id }
    }

    private static func normalized(_ text: String, keepQuestionMark: Bool = false) -> String {
        text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: keepQuestionMark ? " .!\n" : " .!?\n"))
    }

    private static func clock(_ h: Int, _ m: Int) -> String { String(format: "%02d:%02d", h, m) }
}
