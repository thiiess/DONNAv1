import Foundation

/// A change to one existing entry, as understood from a sentence like
/// „verschieb das auf Freitag 14 Uhr". Read by rules first (instant, offline, private);
/// a model is asked only when the rules find nothing.
struct EntryChange: Equatable {
    enum Action: String, CaseIterable { case move, delete, complete, skip, rename, other }

    var action: Action
    /// Start of the new day.
    var day: Date? = nil
    var hour: Int? = nil
    var minute: Int? = nil
    /// „eine Stunde später" — relative to the current time.
    var shiftMinutes: Int? = nil
    var durationMinutes: Int? = nil
    var title: String? = nil
    /// „fängt erst um 23 an": only the start moves, the end stays (R2-06).
    var keepsEnd = false
    /// „das lernen heute auf 15 uhr": the day the entry is on now, said before „auf" (run 3, R3-04).
    var sourceDay: Date? = nil

    /// What changes; `sourceDay` only says where the entry is now.
    static func == (a: EntryChange, b: EntryChange) -> Bool {
        a.action == b.action && a.day == b.day && a.hour == b.hour && a.minute == b.minute && a.shiftMinutes == b.shiftMinutes
            && a.durationMinutes == b.durationMinutes && a.title == b.title && a.keepsEnd == b.keepsEnd
    }

    // MARK: - Rules

    /// `text` should no longer contain the entry's own title (it may hold dates or verbs).
    static func parse(_ text: String, entryStart: Date?, now: Date = Date(), calendar cal: Calendar = .current) -> EntryChange? {
        let t = text.lowercased()
        func has(_ words: String...) -> Bool { words.contains { t.contains($0) } }

        // „ist noch nicht erledigt", „bitte nicht löschen" mean the opposite.
        if t.firstMatch(of: /\b(nicht|nie)\s+(mehr\s+)?(lösch|absag|streich|entfern|erledigt|fertig|abhak|geschafft|verschieb|verleg|umbenenn)/) != nil { return nil }

        if let m = text.firstMatch(of: /(?i)(?:umbenennen|nenn\w*|benenn\w*|heißt jetzt|heißt).*?[„"“'»](.+?)[“"”'«]/) {
            return EntryChange(action: .rename, title: String(m.1).trimmingCharacters(in: .whitespaces))
        }
        // „lösch das laufen heute": with a day it is about that day only (run 3, R3-03).
        if has("lösch", "absag", "streich", "entfern", "fällt aus", "findet nicht statt") || t.firstMatch(of: /\bsag\b.*\bab\b/) != nil {
            return EntryChange(action: .delete, day: day(in: t, entryStart: nil, now: now, cal: cal))
        }
        if has("überspring", "auslassen", "heute nicht", "ausfallen lassen") || t.firstMatch(of: /\blass\b.*\baus(fallen)?\b/) != nil {
            return EntryChange(action: .skip, day: day(in: t, entryStart: nil, now: now, cal: cal))
        }
        if has("erledigt", "fertig", "abhak", "hak ", "geschafft", "ist gemacht", "habe ich gemacht", "hab ich gemacht") {
            return EntryChange(action: .complete)
        }

        var change = EntryChange(action: .move)
        // „von Montag auf Dienstag": what counts comes after the last „auf".
        let target = t.range(of: " auf ", options: .backwards).map { String(t[$0.upperBound...]) } ?? t

        if let m = t.firstMatch(of: /(\d+|eine?r?|zwei|drei|vier|halbe|halben)\s*(stunden?|std|h|minuten|min|tage?n?|wochen?)\s*(später|früher|nach hinten|nach vorne?|eher)/) {
            let amount: Double = switch String(m.1) {
            case "zwei": 2
            case "drei": 3
            case "vier": 4
            case "halbe", "halben": 0.5
            case let n: Double(n) ?? 1
            }
            let unit: Double = m.2.hasPrefix("min") ? 1 : m.2.hasPrefix("tag") ? 1440 : m.2.hasPrefix("woche") ? 10_080 : 60
            let sign: Double = ["früher", "eher"].contains(m.3) || m.3.hasPrefix("nach vorn") ? -1 : 1
            change.shiftMinutes = Int(amount * unit * sign)
            return change
        }
        if let minutes = duration(in: t) {
            change.durationMinutes = minutes
            // „auf 90 Minuten" is a length, not a time of day.
            return change
        }
        change.day = day(in: target, entryStart: entryStart, now: now, cal: cal)
        if let r = t.range(of: " auf ", options: .backwards) {
            change.sourceDay = day(in: String(t[..<r.lowerBound]), entryStart: nil, now: now, cal: cal)
        }
        // „10-14", „17:30 bis 19 Uhr": start and length (R2-04).
        if let span = span(in: target) {
            change.hour = span.hour; change.minute = span.minute; change.durationMinutes = span.minutes
        } else if let (h, m) = time(in: target) ?? (t.firstMatch(of: /\b(fängt|beginnt|startet)\b/) != nil ? bareHour(in: target) : nil) {
            change.hour = h; change.minute = m
            change.keepsEnd = t.firstMatch(of: /\b(fängt|beginnt|startet)\b/) != nil
        }
        return change.day == nil && change.hour == nil ? nil : change
    }

    /// „10-14" → 10:00 for 240 minutes; „22-6" runs past midnight.
    static func span(in t: String) -> (hour: Int, minute: Int, minutes: Int)? {
        guard let m = t.firstMatch(of: /(?:^|[^\d.])\b([01]?\d|2[0-3])(?:[:.]([0-5]\d))?\s*(?:uhr)?\s*(?:-|–|bis)\s*([01]?\d|2[0-4])(?:[:.]([0-5]\d))?\b(?!\.\d)/),
              let a = Int(m.1), let b = Int(m.3) else { return nil }
        let from = a * 60 + (m.2.flatMap { Int($0) } ?? 0), to = b * 60 + (m.4.flatMap { Int($0) } ?? 0)
        guard to != from else { return nil }
        return (a, from % 60, to > from ? to - from : to + 1440 - from)
    }

    /// „fängt erst um 23 an": a number on its own is the hour.
    private static func bareHour(in t: String) -> (Int, Int)? {
        guard let m = t.firstMatch(of: /\b(?:um|ab)\s+([01]?\d|2[0-3])\b(?![.:\d])/), let h = Int(m.1) else { return nil }
        return (h, 0)
    }

    private static func duration(in t: String) -> Int? {
        guard let m = t.firstMatch(of: /(?:dauert|dauer|nur|auf|verläng\w*|verkürz\w*|kürz\w*)\D{0,20}?(\d+(?:[.,]5)?|eine|halbe|anderthalb)\s*(stunden?|std|h\b|minuten|min\b)/) else { return nil }
        let amount: Double = switch String(m.1) {
        case "eine": 1
        case "halbe": 0.5
        case "anderthalb": 1.5
        case let n: Double(n.replacingOccurrences(of: ",", with: ".")) ?? 0
        }
        let minutes = Int(amount * (m.2.hasPrefix("min") ? 1 : 60))
        return (5...1440).contains(minutes) ? minutes : nil
    }

    private static let months = ["januar", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]

    private static func day(in t: String, entryStart: Date?, now: Date, cal: Calendar) -> Date? {
        let today = cal.startOfDay(for: now)
        func plus(_ days: Int, from date: Date? = nil) -> Date? { cal.date(byAdding: .day, value: days, to: date ?? today) }
        func inYear(day: Int, month: Int) -> Date? { DayWords.date(day: day, month: month, now: now) }
        if t.contains("übermorgen") { return plus(2) }
        if t.firstMatch(of: /\bmorgen\b/) != nil { return plus(1) }
        if t.firstMatch(of: /\bheute\b/) != nil { return today }
        if let m = t.firstMatch(of: /\b(\d{1,2})\.\s*(\d{1,2})\.?(?!\d)/), let d = Int(m.1), let mo = Int(m.2) { return inYear(day: d, month: mo) }
        for (index, name) in months.enumerated() {
            if let r = t.range(of: name), let m = t[..<r.lowerBound].firstMatch(of: /(\d{1,2})\.?\s*$/), let d = Int(m.1) {
                return inYear(day: d, month: index + 1)
            }
        }
        // Long and short names („fr", „do"), read the same way as everywhere else.
        if let weekday = DayWords.hits(in: t, now: now).first(where: \.isWeekday) { return weekday.day }
        if t.contains("nächste woche"), let entryStart { return plus(7, from: cal.startOfDay(for: entryStart)) }
        return nil
    }

    private static let numbers = ["eins": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwölf": 12]

    static func time(in t: String) -> (Int, Int)? {
        func evening(_ h: Int) -> Int { h < 12 && (t.contains("abend") || t.contains("nachmittag")) ? h + 12 : h }
        if let m = t.firstMatch(of: /\bhalb\s+(\w+)/), let h = numbers[String(m.1)] ?? Int(m.1), (1...12).contains(h) {
            return (evening(h == 1 ? 12 : h - 1), 30)
        }
        if let m = t.firstMatch(of: /\b([01]?\d|2[0-3]):([0-5]\d)\b/), let h = Int(m.1), let min = Int(m.2) { return (evening(h), min) }
        if let m = t.firstMatch(of: /\b([01]?\d|2[0-3])\s*uhr(?:\s*([0-5]\d))?/), let h = Int(m.1) { return (evening(h), m.2.flatMap { Int($0) } ?? 0) }
        if let m = t.firstMatch(of: /\bum\s+([01]?\d|2[0-3])\b(?![.:\d])/), let h = Int(m.1) { return (evening(h), 0) }
        return nil
    }

    // MARK: - Model

    /// The model learns kind and time of the entry, never its title.
    static func request(text: String, kind: ChatSubject.Kind, start: Date?, durationMinutes: Int?, now: Date = Date(), calendar cal: Calendar = .current) -> ModelRequest {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEEE = yyyy-MM-dd"
        let days = (0..<14).compactMap { cal.date(byAdding: .day, value: $0, to: now) }.map(f.string(from:))
        f.dateFormat = "EEEE, yyyy-MM-dd, HH:mm"
        let name = switch kind { case .event: "Termin"; case .task: "Aufgabe"; case .routine: "Routine" }
        func nullable(_ type: String) -> [String: Any] { ["type": [type, "null"]] }
        return ModelRequest(
            system: """
            Du liest aus einem deutschen Satz, wie ein bestehender Kalendereintrag geändert werden soll.
            action: move (Tag, Uhrzeit oder Dauer ändern), delete (löschen, absagen), complete (ist erledigt), skip (heute auslassen), rename (neuer Titel), other (keine Änderung gemeint oder unklar).
            Nur bei move: day als yyyy-MM-dd, hour und minute im 24-Stunden-Format, durationMinutes. Setze nur, was der Satz ändert, alles andere null. Nur bei rename: title.
            Erfinde nichts. Im Zweifel other.
            """,
            user: """
            Jetzt: \(f.string(from: now))
            Nächste Tage: \(days.joined(separator: "; "))
            Eintrag: \(name)\(start.map { ", aktuell " + f.string(from: $0) } ?? ", ohne Datum")\(durationMinutes.map { ", \($0) Minuten" } ?? "")
            Satz: \(text)
            """,
            schema: [
                "type": "object",
                "properties": [
                    "action": ["type": "string", "enum": Action.allCases.map(\.rawValue)],
                    "day": nullable("string"), "hour": nullable("integer"), "minute": nullable("integer"),
                    "durationMinutes": nullable("integer"), "title": nullable("string"),
                ] as [String: Any],
                "required": ["action", "day", "hour", "minute", "durationMinutes", "title"],
            ])
    }

    init(action: Action, day: Date? = nil, hour: Int? = nil, minute: Int? = nil, shiftMinutes: Int? = nil, durationMinutes: Int? = nil, title: String? = nil) {
        self.action = action
        self.day = day
        self.hour = hour
        self.minute = minute
        self.shiftMinutes = shiftMinutes
        self.durationMinutes = durationMinutes
        self.title = title
    }

    /// nil if the answer names no usable change.
    init?(answer: [String: Any]) {
        guard let action = (answer["action"] as? String).flatMap(Action.init(rawValue:)) else { return nil }
        self.init(action: action)
        switch action {
        case .move:
            day = (answer["day"] as? String).flatMap { DateFormatter.isoDate.date(from: $0) }
            if let h = answer["hour"] as? Int, (0...23).contains(h) {
                hour = h
                minute = min(59, max(0, answer["minute"] as? Int ?? 0))
            }
            if let d = answer["durationMinutes"] as? Int, (5...1440).contains(d) { durationMinutes = d }
            if day == nil && hour == nil && durationMinutes == nil { return nil }
        case .rename:
            guard let new = (answer["title"] as? String)?.trimmingCharacters(in: .whitespaces), !new.isEmpty else { return nil }
            title = new
        default: break
        }
    }
}
