import Foundation

/// Editable view of a pending `[PROPOSAL_DATA]` JSON (V2-S4 „Vorschlag bearbeiten").
///
/// The card's „Ändern" editor works on this value; `json()` writes the edits back into
/// the original dictionary so every field Gemini sent but the editor does not show
/// (notes, isLocked, category, …) survives untouched. Nothing is executed here — the
/// edited JSON still goes through the normal confirm → CommandHandler path.
struct ProposalDraft {

    enum Kind {
        case event, task, routine, routineUpdate, sleep
    }

    let kind: Kind
    var title: String
    /// Event day, or task due date.
    var date: Date
    /// Tasks only: whether a due date is set at all.
    var hasDate: Bool
    /// Tasks only: whether the due date carries a time of day (kept in `start`).
    var hasTime = false
    /// Event start / routine preferred time / bedtime.
    var start: Date
    /// Event end / wake time.
    var end: Date
    /// Events stored as whole-day markers (all-day or annual) only edit the day.
    private(set) var isWholeDay: Bool
    /// „doch um 15 Uhr" turns a whole day into a timed event.
    mutating func makeTimed() { isWholeDay = false; extraDays = 0 }
    /// Whole-day events over several days: the last one. Keeps its distance when the day moves.
    private var extraDays = 0
    private var lastDay: Date { Calendar.current.date(byAdding: .day, value: extraDays, to: date) ?? date }
    /// Routines: length in minutes.
    var durationMinutes: Int
    /// Timed events: preparation time before the event (0 = none).
    var prepMinutes: Int = 0
    /// Events: address or place.
    var place = ""

    /// Routines: no fixed time, DONNA asks the day before.
    var isFlexible = false

    /// Routines: how often. nil if the proposal says nothing about it.
    enum Rhythm: String, CaseIterable { case daily = "Täglich", weekdays = "Mo–Fr", everyOther = "Jeden 2. Tag", custom = "Bestimmte Tage" }
    var rhythm: Rhythm?
    /// Calendar weekdays (1 = Sunday) for `.custom`.
    var days: Set<Int> = []
    private var interval = 2
    /// Routines: the first day of the rhythm, if it is said.
    var startDate: Date?

    private let raw: [String: Any]
    /// The clock of whoever made the draft (the chat's, in tests a fixed one).
    let now: Date

    // MARK: - Parsing

    init?(json: String, now: Date = Date()) {
        guard let dict = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let type = dict["type"] as? String else { return nil }
        self.now = now
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        func time(_ h: String, _ m: String, default dh: Int, on day: Date = today) -> Date {
            cal.date(bySettingHour: dict[h] as? Int ?? dh, minute: dict[m] as? Int ?? 0, second: 0, of: day) ?? day
        }

        raw = dict
        title = dict["title"] as? String ?? ""
        durationMinutes = dict["durationMinutes"] as? Int ?? 30
        hasDate = true
        isWholeDay = false
        place = dict["location"] as? String ?? ""
        startDate = (dict["startDate"] as? String).flatMap { DateFormatter.isoDate.date(from: $0) }
        if let n = dict["intervalDays"] as? Int, n > 1 {
            rhythm = .everyOther
            interval = n
        } else {
            switch (dict["frequency"] as? String).flatMap(RoutineFrequency.init(rawValue:)) {
            case .daily:    rhythm = .daily
            case .weekdays: rhythm = .weekdays
            case .weekly:
                rhythm = .custom
                days = [cal.component(.weekday, from: now)]
            case .custom:
                rhythm = .custom
                // The JSON counts 1 = Monday.
                days = Set((dict["weekdays"] as? [Int] ?? []).filter { (1...7).contains($0) }.map { $0 % 7 + 1 })
            case nil: break
            }
        }

        switch type {
        case "createEvent", "updateEvent":
            guard let day = (dict["date"] as? String).flatMap({ DateFormatter.isoDate.date(from: $0) }) else { return nil }
            kind = .event
            date = day
            start = time("startHour", "startMinute", default: 9, on: day)
            end = time("endHour", "endMinute", default: 10, on: day)
            isWholeDay = (dict["isAllDay"] as? Bool ?? false) || (dict["isAnnual"] as? Bool ?? false)
            prepMinutes = dict["prepMinutes"] as? Int ?? 0
            if isWholeDay, dict["isAnnual"] as? Bool != true, let last = (dict["endDate"] as? String).flatMap({ DateFormatter.isoDate.date(from: $0) }) {
                extraDays = max(0, cal.dateComponents([.day], from: day, to: last).day ?? 0)
            }

        case "createTask", "updateTask":
            kind = .task
            hasTime = dict["dueHour"] is Int
            let due = (dict["dueDate"] as? String).flatMap { DateFormatter.isoDate.date(from: $0) }
            hasDate = due != nil
            date = due ?? today
            start = time("dueHour", "dueMinute", default: 18)
            end = start

        case "createRoutine":
            kind = .routine
            isFlexible = dict["isFlexible"] as? Bool ?? false
            date = today
            start = time("preferredTimeHour", "preferredTimeMinute", default: 9)
            end = start

        case "updateRoutine":
            kind = .routineUpdate
            title = dict["routineTitle"] as? String ?? title
            isFlexible = dict["isFlexible"] as? Bool ?? false
            date = today
            start = time("preferredTimeHour", "preferredTimeMinute", default: 9)
            end = start

        case "setSleepWindow":
            kind = .sleep
            date = today
            start = time("bedtimeHour", "bedtimeMinute", default: 23)
            end = time("wakeHour", "wakeMinute", default: 7)

        default:
            // skipRoutine and anything unknown: nothing meaningful to edit.
            return nil
        }
    }

    // MARK: - Writing back

    /// The original JSON with the edited fields replaced. Returns nil if serialisation fails.
    func json() -> String? {
        var out = raw
        let cal = Calendar.current
        func put(_ date: Date, hour h: String, minute m: String) {
            out[h] = cal.component(.hour, from: date)
            out[m] = cal.component(.minute, from: date)
        }
        func putTimeAndRhythm() {
            if isFlexible {
                out["isFlexible"] = true
                out.removeValue(forKey: "preferredTimeHour")
                out.removeValue(forKey: "preferredTimeMinute")
            } else {
                out.removeValue(forKey: "isFlexible")
                put(start, hour: "preferredTimeHour", minute: "preferredTimeMinute")
            }
            guard let rhythm else { return }
            out.removeValue(forKey: "weekdays")
            out.removeValue(forKey: "intervalDays")
            if let startDate { out["startDate"] = DateFormatter.isoDate.string(from: startDate) } else { out.removeValue(forKey: "startDate") }
            switch rhythm {
            case .daily:      out["frequency"] = "daily"
            case .weekdays:   out["frequency"] = "weekdays"
            case .everyOther: out["frequency"] = "custom"; out["intervalDays"] = interval
            case .custom:     out["frequency"] = "custom"; out["weekdays"] = days.map { ($0 + 5) % 7 + 1 }.sorted()
            }
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)

        switch kind {
        case .event:
            if !trimmed.isEmpty { out["title"] = trimmed }
            out["date"] = DateFormatter.isoDate.string(from: date)
            let typed = place.trimmingCharacters(in: .whitespacesAndNewlines)
            // Empty only if there was one: „no change" for an existing entry.
            if !typed.isEmpty || raw["location"] is String { out["location"] = typed }
            out.removeValue(forKey: "allowSleepHours")   // was given for the old time
            if extraDays > 0 { out["endDate"] = DateFormatter.isoDate.string(from: lastDay) }
            if !isWholeDay {
                out["isAllDay"] = false
                let (s, e) = normalizedEventTimes
                put(s, hour: "startHour", minute: "startMinute")
                put(e, hour: "endHour", minute: "endMinute")
                out["prepMinutes"] = prepMinutes > 0 ? prepMinutes : NSNull()
            }
        case .task:
            if !trimmed.isEmpty { out["title"] = trimmed }
            if hasDate {
                out["dueDate"] = DateFormatter.isoDate.string(from: date)
            } else {
                out.removeValue(forKey: "dueDate")
            }
            // A day or time picked in the editor replaces the week window.
            if out["within"] != nil, !hasDate || hasTime || (raw["dueDate"] as? String) != out["dueDate"] as? String {
                out.removeValue(forKey: "within")
            }
            if hasDate && hasTime {
                put(start, hour: "dueHour", minute: "dueMinute")
            } else {
                out.removeValue(forKey: "dueHour")
                out.removeValue(forKey: "dueMinute")
            }
        case .routine:
            if !trimmed.isEmpty { out["title"] = trimmed }
            putTimeAndRhythm()
            out["durationMinutes"] = durationMinutes
        case .routineUpdate:
            putTimeAndRhythm()
            out["durationMinutes"] = durationMinutes
        case .sleep:
            put(start, hour: "bedtimeHour", minute: "bedtimeMinute")
            put(end, hour: "wakeHour", minute: "wakeMinute")
        }

        guard let data = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Set when the length is known and the end really is after midnight.
    private var endDayFollows: Bool { end > start && !Calendar.current.isDate(end, inSameDayAs: start) }

    /// Start/end on the same clock as the pickers; an end at or before the start keeps
    /// the originally proposed length instead of producing a negative event.
    var normalizedEventTimes: (start: Date, end: Date) {
        let cal = Calendar.current
        let s = cal.dateComponents([.hour, .minute], from: start)
        let e = cal.dateComponents([.hour, .minute], from: end)
        let startMin = (s.hour ?? 0) * 60 + (s.minute ?? 0)
        var endMin = (e.hour ?? 0) * 60 + (e.minute ?? 0)
        if endMin < startMin, Self.isOvernight(raw) || endMin <= 6 * 60 || endDayFollows {
            endMin += 24 * 60   // „22 bis 2 Uhr"
        } else if endMin <= startMin {
            let original = Self.originalLength(raw) ?? 60
            endMin = min(startMin + original, 23 * 60 + 59)
        }
        let day = cal.startOfDay(for: date)
        return (day.addingTimeInterval(TimeInterval(startMin * 60)),
                day.addingTimeInterval(TimeInterval(endMin * 60)))
    }

    private static func isOvernight(_ raw: [String: Any]) -> Bool {
        guard let sh = raw["startHour"] as? Int, let eh = raw["endHour"] as? Int else { return false }
        return eh * 60 + (raw["endMinute"] as? Int ?? 0) < sh * 60 + (raw["startMinute"] as? Int ?? 0)
    }

    private static func originalLength(_ raw: [String: Any]) -> Int? {
        guard let sh = raw["startHour"] as? Int, let eh = raw["endHour"] as? Int else { return nil }
        let len = (eh * 60 + (raw["endMinute"] as? Int ?? 0)) - (sh * 60 + (raw["startMinute"] as? Int ?? 0))
        return len > 0 ? len : nil
    }

    // MARK: - Summary

    /// One German sentence describing the edited proposal, shown on the card and logged
    /// in the chat so the history reflects what was actually confirmed.
    var summary: String {
        let typed = place.trimmingCharacters(in: .whitespacesAndNewlines)
        return sentence + (kind == .event && !typed.isEmpty ? " Ort: \(typed)." : "")
    }

    private var sentence: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .event:
            let day = Self.dayFormatter.string(from: date)
            if extraDays > 0 { return "Termin „\(name)“ vom \(day) bis \(Self.dayFormatter.string(from: lastDay)), ganztägig." }
            if raw["isAnnual"] as? Bool == true { return "Termin „\(name)“ am \(day), jedes Jahr." }
            if isWholeDay { return "Termin „\(name)“ am \(day), ganztägig." }
            let (s, e) = normalizedEventTimes
            if let rec = (raw["recurrence"] as? String).flatMap(EventRecurrence.init(rawValue:)) {
                return "Serientermin „\(name)“ \(rec.label) ab \(day), \(Self.clock(s))–\(Self.clock(e)) Uhr."
            }
            let prep = prepMinutes > 0 ? " Davor \(prepMinutes) Minuten Vorbereitung." : ""
            return "Termin „\(name)“ am \(day) von \(Self.clock(s)) bis \(Self.clock(e)) Uhr.\(prep)"
        case .task:
            // A week window (TaskWindow): the week is what the user said, the Sunday the last day.
            if hasDate, !hasTime, let week = ["nextWeek": "nächste Woche", "thisWeek": "diese Woche"][raw["within"] as? String ?? ""] {
                return "Aufgabe „\(name)“ für \(week), Zeit bis \(Self.dayFormatter.string(from: date))."
            }
            return hasDate
                ? "Aufgabe „\(name)“, fällig am \(Self.dayFormatter.string(from: date))\(hasTime ? " um \(Self.clock(start)) Uhr" : "")."
                : "Aufgabe „\(name)“ ohne Fälligkeitsdatum."
        case .routine:
            let part = (raw["dayPart"] as? String).flatMap(DayPart.init(rawValue:)).map { " (\($0.label))" } ?? ""
            let kind = RoutineKind.resolve(raw.merging(["title": name]) { $1 })
            if kind != .build { return "Routine „\(name)“\(rhythmText) um \(Self.clock(start)) Uhr.\(kind.note)" }
            return isFlexible
                ? "Routine „\(name)“\(rhythmText), \(durationMinutes) Minuten. Nach der Uhrzeit\(part) frage ich dich am Tag davor."
                : "Routine „\(name)“\(rhythmText) um \(Self.clock(start)) Uhr, \(durationMinutes) Minuten."
        case .routineUpdate:
            guard rhythm != nil else { return "Routine „\(name)“ künftig um \(Self.clock(start)) Uhr, \(durationMinutes) Minuten." }
            let part = (raw["dayPart"] as? String).flatMap(DayPart.init(rawValue:)).map { " (\($0.label))" } ?? ""
            return isFlexible
                ? "Routine „\(name)“ künftig\(rhythmText), \(durationMinutes) Minuten. Nach der Uhrzeit\(part) frage ich dich am Tag davor."
                : "Routine „\(name)“ künftig\(rhythmText) um \(Self.clock(start)) Uhr, \(durationMinutes) Minuten."
        case .sleep:
            return "Schlafzeit für jeden Tag: \(Self.clock(start)) bis \(Self.clock(end)) Uhr."
        }
    }

    private var rhythmText: String {
        let start = startDate.map { " ab " + Self.dayFormatter.string(from: $0) } ?? ""
        return rhythmName + start
    }

    private var rhythmName: String {
        switch rhythm {
        case .daily:      return " täglich"
        case .weekdays:   return " montags bis freitags"
        case .everyOther: return " jeden \(interval). Tag"
        case .custom:     return " " + Routine.weekdayOrder.filter(days.contains).compactMap { Routine.weekdayShort[$0] }.joined(separator: ", ")
        case nil:         return ""
        }
    }

    private static func clock(_ date: Date) -> String { clockFormatter.string(from: date) }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEEE, d. MMMM"
        return f
    }()
}
