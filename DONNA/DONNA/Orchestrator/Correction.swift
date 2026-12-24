import Foundation

/// „Freitag ist der 18.12.", „nein, erst um 11": said right after something was entered, it
/// corrects that entry. It used to become a second one next to the wrong one.
@MainActor
enum Correction {
    private static let objection = /\b(nein|nee|ne|falsch|stimmt nicht|sondern|meinte|gemeint|doch|eigentlich|sollte|quatsch|korrigier\w*|berichtig\w*|änder\w*|nicht)\b/

    static func isObjection(_ text: String) -> Bool { text.lowercased().firstMatch(of: objection) != nil }

    /// Only times and small words, or an objection: not a new entry of its own.
    static func concerns(_ text: String, title: String) -> Bool {
        guard !text.hasSuffix("?") else { return false }
        // „termin am 31.2. 10 uhr" is a new one (R2-01). „der Termin ist erst um 10" still means the one from just before.
        let t = text.lowercased()
        if t.range(of: "(?<!der |den |dem |dieser |diesen |dieses |mein |meinen |unser )\\btermin(e)?\\b", options: .regularExpression) != nil,
           EntryTalk.match(title: title, in: t) == 0 { return false }
        switch ProposalTalk.read(cleaned(text), title: title, start: nil) {
        case .change, .longer: return true
        case .no:              return EntryChange.parse(cleaned(text), entryStart: nil)?.action == .delete
        case .askModel:        return isObjection(text)
        case .yes, .somethingElse: return false
        }
    }

    static func change(in text: String, for entry: EntryTalk.Entry, now: Date = Date()) -> EntryChange? {
        let rest = cleaned(text)
        if let minutes = entry.minutes, case .longer(let more) = ProposalTalk.read(rest, title: entry.subject.title, start: entry.start, now: now) {
            return minutes + more > 0 ? EntryChange(action: .move, durationMinutes: minutes + more) : nil
        }
        guard case .change(var change) = ProposalTalk.read(rest, title: entry.subject.title, start: entry.start, now: now) else {
            let parsed = EntryChange.parse(rest, entryStart: entry.start, now: now)
            return parsed?.action == .delete ? parsed : nil
        }
        // „10:50-11:30" carries its length.
        if let clock = RoutineTalk.clock(in: rest), let minutes = clock.minutes, entry.minutes != nil, change.hour != nil { change.durationMinutes = minutes }
        return change
    }

    private static let words = [1: "eins?", 2: "zwei", 3: "drei", 4: "vier", 5: "fünf", 6: "sechs", 7: "sieben", 8: "acht", 9: "neun", 10: "zehn", 11: "elf", 12: "zwölf"]

    /// Whether a sentence mentions this hour: „12", „zwölf", „halb eins" for 12:30, „4" for 16.
    static func names(hour: Int?, in text: String) -> Bool {
        guard let hour else { return false }
        // „18.12." and „18. Dezember" are days.
        let t = text.lowercased().replacing(/\b\d{1,2}\.\s?(0?[1-9]|1[0-2])\b\.?(?!\d)/, with: " ").replacing(/\b\d{1,2}\.\s*[a-zä]{3,}/, with: " ")
        func has(_ h: Int) -> Bool {
            t.range(of: "(?<![\\d.:])0?\(h)(?=[:.]\\d\\d|\\s*uhr|\\s*(-|–|bis)|\\b)", options: .regularExpression) != nil
                || words[h].map { t.range(of: "\\b\($0)\\b", options: .regularExpression) != nil } == true
        }
        let short = hour > 12 ? hour - 12 : hour
        if has(hour) || (hour > 12 && has(short)) { return true }
        return t.contains("halb") && has(short % 12 + 1)
    }

    /// „nicht Samstag, sondern Freitag" → „Freitag".
    private static func cleaned(_ text: String) -> String {
        text.replacing(/(?i)\bnicht\s+(am\s+|den\s+|der\s+|um\s+)?(\w*tag|mittwoch|sonnabend|heute|morgen|übermorgen|\d{1,2}([.:]\d{1,2})?\.?(\s*uhr)?)/, with: " ")
            .replacing(/(?i)\b(ist|war|wäre|meinte|meine|gemeint|falsch|stimmt|sondern|eigentlich|richtig|quatsch|sorry|ups|also|damit|habe|hab|sein|korrigiere?|berichtige?|ändere?|findet)\b/, with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}
