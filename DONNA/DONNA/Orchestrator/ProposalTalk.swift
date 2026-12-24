import Foundation

/// Answering an open proposal by writing (Spec V1 §12): „ja", „lieber 30 Minuten später",
/// „eine Stunde länger". Rules only; what they cannot read goes to the model without the title.
enum ProposalTalk {
    enum Answer: Equatable { case yes, no, change(EntryChange), longer(Int), askModel, somethingElse }

    private static let yes: Set<String> = ["ja", "ja bitte", "ja gerne", "ja passt", "ja genau", "ja mach das", "passt", "passt so", "genau", "ok", "okay", "bestätigen",
                                           "mach das", "gern", "gerne", "jo", "jau", "jap", "klar", "in ordnung", "sehr gut",
                                           // Karl (replay of run 2): „Ja, bitte eintragen."
                                           "eintragen", "bitte eintragen", "ja eintragen", "ja bitte eintragen", "trag ein", "trag das ein", "ja trag das ein",
                                           "ja bitte trag das ein", "bitte trag das ein", "das passt", "ja das passt", "ja gerne eintragen", "gerne eintragen"]
    private static let no: Set<String> = ["nein", "nein danke", "nee", "ne", "doch nicht", "ablehnen", "abbrechen", "lass es", "lieber nicht", "lass mal"]

    /// Everything a pure change of time can consist of.
    private static let known: Set<String> = Set("""
    wäre wär würde besser falsch gesagt hab habe meinte meine gemeint eigentlich sorry richtig sondern lieber bitte kannst können könntest du das den die der es ihn sie wir ich doch mach mache leg lege verschieb verschiebe verleg ne nein ja nee aber auf um besser am an \
    erst eher oder dann geht mir passt wie eine einer einen ein und nur länger kürzer dauert dauer stunde stunden std minute minuten min tag tage tagen woche wochen später früher nach \
    hinten vorne vorn halbe halben anderthalb halb heute morgen übermorgen nächste nächsten abend abends nachmittag nachmittags früh mittag mittags vormittag uhr gegen so von bis ab \
    montag dienstag mittwoch donnerstag freitag samstag sonnabend sonntag januar februar märz april mai juni juli august september oktober november dezember \
    eins zwei drei vier fünf sechs sieben acht neun zehn elf zwölf statt noch mal vielleicht schon im in zu mit ganz ohne termin aufgabe routine nenn nenne heißt soll sollte heißen
    """.split { $0.isWhitespace }.map(String.init))

    static func read(_ text: String, title: String, start: Date?, now: Date = Date()) -> Answer {
        let plain = text.lowercased().replacingOccurrences(of: ",", with: "").trimmingCharacters(in: CharacterSet(charactersIn: " .!,\n"))
        if yes.contains(plain) { return .yes }
        if no.contains(plain) { return .no }
        let rest = cleaned(text.replacingOccurrences(of: title, with: " ", options: .caseInsensitive))
        if let change = EntryChange.parse(rest, entryStart: start, now: now), change.action == .rename { return .change(change) }

        let unknown = rest.components(separatedBy: CharacterSet.letters.inverted)
            .filter { $0.count > 2 && !known.contains($0.lowercased()) }
        // A new noun („Zahnarzt morgen um 10") is another matter, not a change of this one.
        if unknown.contains(where: { $0.first?.isUppercase == true }) { return .somethingElse }
        if let minutes = longer(in: rest.lowercased()) { return .longer(minutes) }
        guard let change = EntryChange.parse(rest, entryStart: start, now: now) else { return .askModel }
        switch change.action {
        case .delete: return .no
        case .move:   return unknown.isEmpty ? .change(change) : .askModel
        default:      return .somethingElse
        }
    }

    /// „nicht Samstag, sondern Freitag" → „Freitag"; small words of a correction go.
    static func cleaned(_ text: String) -> String {
        text.replacing(/(?i)\bnicht\s+(am\s+|den\s+|der\s+|um\s+)?(\w*tag|mittwoch|sonnabend|heute|morgen|übermorgen|\d{1,2}([.:]\d{1,2})?\.?(\s*uhr)?)/, with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// The words of an answer DONNA cannot place, for „… verstehe ich hier nicht".
    static func unknownWords(_ text: String, title: String) -> [String] {
        cleaned(text.replacingOccurrences(of: title, with: " ", options: .caseInsensitive))
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { $0.count > 2 && !known.contains($0.lowercased()) && !yes.contains($0.lowercased()) && !no.contains($0.lowercased()) }
    }

    /// „eine halbe Stunde länger" → 30, „20 Minuten kürzer" → -20.
    static func longer(in t: String) -> Int? {
        guard let m = t.firstMatch(of: /(\d+|halbe|eine|anderthalb|zwei|drei)\s*(stunden?|std|minuten|min)\s*(länger|kürzer)/) else { return nil }
        let amount: Double = switch String(m.1) {
        case "halbe": 0.5
        case "eine": 1
        case "anderthalb": 1.5
        case "zwei": 2
        case "drei": 3
        case let n: Double(n) ?? 0
        }
        return Int(amount * (m.2.hasPrefix("min") ? 1 : 60)) * (m.3 == "kürzer" ? -1 : 1)
    }
}

extension ProposalDraft {
    /// Day and time as one date; nil where a proposal has none.
    var moment: Date? {
        let cal = Calendar.current
        switch kind {
        case .event: return isWholeDay ? cal.startOfDay(for: date) : normalizedEventTimes.start
        case .task:  return hasDate ? (hasTime ? at(start, on: date) : cal.startOfDay(for: date)) : nil
        case .routine, .routineUpdate, .sleep: return start
        }
    }

    private func at(_ time: Date, on day: Date) -> Date {
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        return Calendar.current.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: day) ?? day
    }

    /// False if the change makes no sense for this kind of proposal.
    mutating func apply(_ change: EntryChange) -> Bool {
        let cal = Calendar.current
        if change.action == .rename {
            guard kind != .routineUpdate, kind != .sleep, let new = change.title else { return false }
            title = new
            return true
        }
        guard change.action == .move else { return false }
        func moved(_ from: Date) -> Date {
            if let shift = change.shiftMinutes {
                return (shift % 1440 == 0 ? cal.date(byAdding: .day, value: shift / 1440, to: from) : cal.date(byAdding: .minute, value: shift, to: from)) ?? from
            }
            let hour = change.hour ?? cal.component(.hour, from: from)
            let minute = change.hour != nil ? change.minute ?? 0 : cal.component(.minute, from: from)
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: change.day ?? from) ?? from
        }
        switch kind {
        case .event:
            let times = normalizedEventTimes
            var length = isWholeDay ? 60 * 60 : times.end.timeIntervalSince(times.start)
            if let minutes = change.durationMinutes { length = TimeInterval(minutes * 60) }
            // „fängt erst um 23 an": the end stays.
            if change.keepsEnd, !isWholeDay, change.durationMinutes == nil {
                let newStart = moved(times.start)
                if times.end > newStart { length = times.end.timeIntervalSince(newStart) }
            }
            let timeOnly = change.hour != nil || change.durationMinutes != nil || (change.shiftMinutes ?? 1440) % 1440 != 0
            if isWholeDay, !timeOnly {
                date = cal.startOfDay(for: moved(date))
                return true
            }
            if isWholeDay { guard change.hour != nil else { return false }; makeTimed() }
            start = moved(isWholeDay ? date : times.start)
            end = start.addingTimeInterval(length)
            date = cal.startOfDay(for: start)
            return true
        case .task:
            guard change.durationMinutes == nil else { return false }
            let from = moment ?? (change.hour == nil ? cal.startOfDay(for: now) : now)
            let to = moved(from)
            hasTime = hasTime || change.hour != nil || (change.shiftMinutes ?? 1440) % 1440 != 0
            hasDate = true
            date = cal.startOfDay(for: to)
            if hasTime { start = to }
            return true
        case .routine, .routineUpdate:
            guard change.day == nil, change.shiftMinutes.map({ abs($0) < 1440 }) ?? true else { return false }
            if let minutes = change.durationMinutes { durationMinutes = minutes } else {
                guard !isFlexible || change.hour != nil else { return false }
                start = moved(start)
                isFlexible = false
            }
            return true
        case .sleep:
            return false
        }
    }

    mutating func lengthen(by minutes: Int) -> Bool {
        switch kind {
        case .event where !isWholeDay:
            let times = normalizedEventTimes
            let length = times.end.timeIntervalSince(times.start) / 60 + Double(minutes)
            guard (5...1440).contains(length) else { return false }
            end = times.start.addingTimeInterval(length * 60)
            return true
        case .routine, .routineUpdate:
            guard (5...480).contains(durationMinutes + minutes) else { return false }
            durationMinutes += minutes
            return true
        default:
            return false
        }
    }
}
