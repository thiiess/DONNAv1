import Foundation

/// Clear new entries read on the device, without Gemini (last fixes before run 2):
/// „zahnarzt mi 8:30", „schicht fr 15-20", „geschenk für lea bis samstag", and several in one
/// message („zahnarzt mi 8.30 elternabend do 19uhr"). Strict on purpose: anything unclear, any
/// word that could mean a change, a question, a wish or a rhythm, and the sentence goes the
/// existing way.
enum SimpleEntry {
    enum Item: Equatable {
        case event(String, Date, Date)
        case task(String, Date)
        /// „milch kaufen": a clear thing to do without a date. Only ever next to a dated entry.
        case todo(String)

        var title: String {
            switch self { case .event(let t, _, _), .task(let t, _), .todo(let t): t }
        }
        var isTodo: Bool { if case .todo = self { true } else { false } }
    }

    struct Reading {
        var items: [Item]
        /// Parts of the message that were not understood; only ever non-empty next to two or more entries.
        var unread: [String]
    }

    /// One part of a message: an entry read on the device, or text it could not read.
    enum Part: Equatable {
        case item(Item)
        case unread(String)
    }

    // MARK: - Reading

    /// nil = not for the device. A single entry is only taken when nothing is left over.
    static func read(_ text: String, now: Date = Date()) -> Reading? {
        let t = normalized(text)
        guard !t.isEmpty, !text.trimmingCharacters(in: .whitespaces).hasSuffix("?"), !DayWords.isRecurring(text),
              !words(of: t).contains(where: blocked.contains) else { return nil }
        let parts = self.parts(of: t, now: now)
        let items = sharingKind(parts.compactMap { if case .item(let i) = $0 { i } else { nil } })
        let unread = parts.compactMap { if case .unread(let s) = $0 { s } else { nil } }
        // A lone thing to do goes the existing way; next to an appointment it joins the card.
        guard items.contains(where: { !$0.isTodo }) else { return nil }
        if items.count == 1, unread.isEmpty { return Reading(items: items, unread: []) }
        if items.count >= 2 { return Reading(items: items, unread: unread) }
        return nil
    }

    /// „klausur statistik 4.1., bio 7.1. und orga 11.1.": the kind named first counts for every
    /// part that is a single word (run 2, R2-12). „Klausur Bio", never just „Bio".
    private static let kinds: Set<String> = ["klausur", "prüfung", "vorlesung", "seminar", "tutorium", "übung", "referat", "präsentation",
                                             "schicht", "nachtschicht", "frühschicht", "spätschicht", "probe", "training"]
    /// „zahnarzt 7.1." next to an exam stays its own appointment.
    private static let ownAppointments: Set<String> = ["friseur", "kino", "essen", "meeting", "termin", "party", "geburtstag", "besuch", "treffen",
                                                       "physio", "physiotherapie", "therapie", "therapeut", "yoga", "gym", "sport", "fußball", "date",
                                                       "konzert", "theater", "einkaufen", "arbeit", "frühstück", "mittagessen", "abendessen", "kita", "schule"]
    private static func isOwnAppointment(_ word: String) -> Bool {
        ownAppointments.contains(word) || ["arzt", "ärztin", "doktor", "praxis", "amt", "bank", "werkstatt"].contains { word.hasSuffix($0) }
    }

    static func sharingKind(_ items: [Item]) -> [Item] {
        guard items.count >= 2, case .event(let first, _, _) = items[0] else { return items }
        let words = first.split(separator: " ")
        guard words.count >= 2, let kind = words.first, kinds.contains(kind.lowercased()) else { return items }
        return items.enumerated().map { index, item in
            guard index > 0, case .event(let title, let start, let end) = item, !title.contains(" "), !kinds.contains(title.lowercased()),
                  !isOwnAppointment(title.lowercased()) else { return item }
            return .event("\(kind) \(title)", start, end)
        }
    }

    /// The message split at every clear entry; what lies between is one unread part each.
    /// Lenient: used to see what a model's single proposal left out.
    static func parts(of text: String, now: Date = Date()) -> [Part] {
        let t = normalized(text)
        let tokens = t.split(separator: " ").map(String.init)
        var parts: [Part] = []
        var pending: [String] = []
        func flushUnread() {
            let s = pending.filter { !["und", "sowie", "dann", "auch"].contains($0) }.joined(separator: " ")
            if !s.isEmpty { parts.append(.unread(s)) }
            pending = []
        }
        for group in groups(tokens, now: now) {
            if let item = group.item, !group.words.contains(where: blocked.contains), !DayWords.isRecurring(group.words.joined(separator: " ")) {
                flushUnread()
                parts.append(.item(item))
            } else if group.isUndated, let name = todo(group.title) {
                flushUnread()
                parts.append(.item(.todo(name)))
            } else {
                pending += group.words
            }
        }
        flushUnread()
        return parts
    }

    // MARK: - Grouping

    private enum Token {
        case word(String)
        case day(Date)
        case time(Int, Int, end: (Int, Int)?)
        case deadline(Date)
        case skip
        case unclear
    }

    private struct Group {
        var words: [String] = []
        var title: [String] = []
        var day: Date?
        var time: (Int, Int, end: (Int, Int)?)?
        var due: Date?
        var unclear = false

        var isUndated: Bool { day == nil && time == nil && due == nil && !unclear }
        var isComplete: Bool { !title.isEmpty && ((day != nil && time != nil && due == nil) || (due != nil && day == nil && time == nil)) }

        var item: Item? {
            guard isComplete, !unclear, title.count <= 4 else { return nil }
            let name = SimpleEntry.title(title)
            if let due { return .task(name, due) }
            guard let day, let time else { return nil }
            let cal = Calendar.current
            guard let start = cal.date(bySettingHour: time.0, minute: time.1, second: 0, of: day) else { return nil }
            var end = start.addingTimeInterval(3600)
            if let e = time.end, let until = cal.date(bySettingHour: e.0, minute: e.1, second: 0, of: day) {
                // „22-6": ends the next day.
                end = until > start ? until : cal.date(byAdding: .day, value: 1, to: until) ?? until
            }
            return .event(name, start, end)
        }
    }

    private static func groups(_ tokens: [String], now: Date) -> [Group] {
        var result: [Group] = []
        var current = Group()
        var i = 0
        func close() { if !current.words.isEmpty { result.append(current) }; current = Group() }
        while i < tokens.count {
            let (token, used) = classify(tokens, at: i, now: now)
            let raw = Array(tokens[i..<min(tokens.count, i + used)])
            switch token {
            case .word(let w):
                // A new title after a complete entry, or after a thing to do („paket abholen, mama
                // anrufen"), starts the next entry. „kuchen backen für oma" stays together.
                if current.isComplete || (current.isUndated && current.title.last.map(todoVerbs.contains) == true && !small.contains(w)) { close() }
                current.title.append(w)
            case .day(let d):
                if current.day != nil || current.due != nil { if current.isComplete { close() } else { current.unclear = true } }
                current.day = d
            case .time(let h, let m, let end):
                if current.time != nil { if current.isComplete { close() } else { current.unclear = true } }
                current.time = (h, m, end)
            case .deadline(let d):
                if current.due != nil || current.day != nil { if current.isComplete { close() } else { current.unclear = true } }
                current.due = d
            case .skip:
                break
            case .unclear:
                current.unclear = true
            }
            current.words += raw
            i += used
        }
        close()
        return result
    }

    // MARK: - Tokens

    private static let weekdays: [String: Int] = [
        "montag": 2, "dienstag": 3, "mittwoch": 4, "donnerstag": 5, "freitag": 6, "samstag": 7, "sonnabend": 7, "sonntag": 1,
    ]
    private static let shortDays: [String: Int] = ["mo": 2, "di": 3, "mi": 4, "do": 5, "fr": 6, "sa": 7, "so": 1]

    private static func classify(_ tokens: [String], at i: Int, now: Date) -> (Token, Int) {
        let w = tokens[i]
        let next = i + 1 < tokens.count ? tokens[i + 1] : nil
        let previous = i > 0 ? tokens[i - 1] : nil
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)

        if ["und", "am", "sowie"].contains(w) { return (.skip, 1) }
        if w == "um", let next, let time = clock(next, afterDay: true, afterUm: true) { return (time, 2) }
        if w == "bis", let next {
            if let day = day(next, previous: nil, next: i + 2 < tokens.count ? tokens[i + 2] : nil, today: today) { return (.deadline(day), 2) }
            return (.unclear, 1)
        }
        // „dienstag nächste woche", „nächste woche dienstag": the day of that week, and none of these
        // words in the title (run 3, R3-02). „nächste woche" without a day is not one day.
        let weekWords: Set<String> = ["nächste", "nächsten", "übernächste", "übernächsten"]
        if let n = weekdays[w] ?? (previous == "am" ? shortDays[w] : nil), let next, weekWords.contains(next),
           i + 2 < tokens.count, tokens[i + 2] == "woche", let date = DayWords.weekday(n, weeksAhead: next.hasPrefix("über") ? 2 : 1, now: today) {
            return (.day(date), 3)
        }
        if weekWords.contains(w), next == "woche" {
            var j = i + 2
            if j < tokens.count, tokens[j] == "am" { j += 1 }
            if j < tokens.count, let n = weekdays[tokens[j]] ?? shortDays[tokens[j]],
               let date = DayWords.weekday(n, weeksAhead: w.hasPrefix("über") ? 2 : 1, now: today) {
                return (.day(date), j - i + 1)
            }
            return (.unclear, 2)
        }
        // „nächsten dienstag", „kommenden freitag": the coming one, the word itself is no title.
        if ["nächsten", "kommenden", "diesen"].contains(w), let next, weekdays[next] != nil { return (.skip, 1) }
        if let day = day(w, previous: previous, next: next, today: today) { return (.day(day), 1) }
        let afterDay = previous.map { day($0, previous: nil, next: w, today: today) != nil || $0 == "um" } ?? false
        if let time = clock(w, afterDay: afterDay) { return (time, 1) }
        if w.allSatisfy({ $0.isLetter || $0 == "-" }), w.first?.isLetter == true { return (.word(w), 1) }
        return (.unclear, 1)
    }

    private static func day(_ w: String, previous: String?, next: String?, today: Date) -> Date? {
        let cal = Calendar.current
        func plus(_ n: Int) -> Date? { cal.date(byAdding: .day, value: n, to: today) }
        func weekday(_ n: Int) -> Date? {
            let ahead = (n - cal.component(.weekday, from: today) + 7) % 7
            return plus(ahead == 0 ? 7 : ahead)
        }
        switch w {
        case "heute": return plus(0)
        case "morgen": return previous == "guten" ? nil : plus(1)
        case "übermorgen": return plus(2)
        default: break
        }
        if let n = weekdays[w] { return weekday(n) }
        // „mi 8:30", „am do": short names only next to a time or after „am".
        if let n = shortDays[w], previous == "am" || next.map({ clock($0, afterDay: true) != nil || $0 == "um" }) == true { return weekday(n) }
        // „27.12." is a date; „8.30" next to a weekday is a time (handled by `clock`).
        if let m = w.wholeMatch(of: /(\d{1,2})\.(\d{1,2})\.?/), let d = Int(m.1), let mo = Int(m.2), (1...31).contains(d), (1...12).contains(mo),
           w.hasSuffix(".") || previous.map({ weekdays[$0] == nil && shortDays[$0] == nil }) ?? true,
           let date = DayWords.date(day: d, month: mo, now: today) {
            return date
        }
        return nil
    }

    /// „8:30", „19uhr", „15-20", „18-19:30", „8.30" (after a day word, or when it cannot be a date).
    private static func clock(_ w: String, afterDay: Bool, afterUm: Bool = false) -> Token? {
        func hm(_ s: Substring) -> (Int, Int)? {
            let p = s.split(whereSeparator: { $0 == ":" || $0 == "." })
            guard let h = Int(p[0]), (0...23).contains(h) else { return nil }
            let m = p.count > 1 ? Int(p[1]) : 0
            guard let m, (0...59).contains(m), p.count <= 2, p.count == 1 || p[1].count == 2 else { return nil }
            return (h, m)
        }
        if let m = w.wholeMatch(of: /(\d{1,2}(?:[:.]\d{2})?)(?:uhr)?-(\d{1,2}(?:[:.]\d{2})?)(?:uhr)?/), let a = hm(m.1), let b = hm(m.2) {
            return .time(a.0, a.1, end: b)
        }
        if let m = w.wholeMatch(of: /(\d{1,2}(?::\d{2})?)uhr/), let a = hm(m.1) { return .time(a.0, a.1, end: nil) }
        if w.wholeMatch(of: /\d{1,2}:\d{2}/) != nil, let a = hm(w[...]) { return .time(a.0, a.1, end: nil) }
        if let m = w.wholeMatch(of: /(\d{1,2})\.(\d{2})/), let a = hm(w[...]) {
            // „8.12" could be a date: only a time next to a day word or when no month fits.
            if afterDay || (Int(m.2) ?? 0) > 12 || Int(m.2) == 0 { return .time(a.0, a.1, end: nil) }
            return nil
        }
        // A bare number is an hour only after „um": „morgen 10" could be anything.
        if afterUm, let n = Int(w), (0...23).contains(n), w.count <= 2 { return .time(n, 0, end: nil) }
        return nil
    }

    // MARK: - Words

    /// Words that make a sentence more than a new entry: questions, changes, wishes, doubt, rhythms.
    static let blocked: Set<String> = Set("""
    was wie wann wo wer warum welche welcher welches wieso weshalb kannst könntest kann könnte sag zeig zeige gib erzähl erklär hilf helfen \
    verschieb verschiebe verschieben verleg verlege verlegen lösch lösche löschen streich streiche absagen sag ab abgesagt fällt entfällt \
    schieb schiebe schieben legen lege packen packe setzen setze rücken rücke tauschen \
    ändere ändern änder mach mache machen trag erinner erinnere erinnern \
    nicht kein keine keinen keiner keins statt stattdessen dafür aber sondern oder doch lieber vielleicht ungefähr etwa circa ca glaube glaub denke wohl eventuell evtl \
    ich du mir mich dir dich wir uns er sie es man bin bist ist sind war hab habe hast hat haben will willst möchte möchtest muss musst soll sollte würde \
    jeden jede jedes jeder alle immer täglich wöchentlich regelmäßig ab \
    der die das den dem des ein eine einen einem einer so mal noch schon gerade jetzt gleich bald später früher nachher irgendwann \
    termin termine aufgabe aufgaben routine routinen
    """.split { $0.isWhitespace }.map(String.init))

    /// The last word of a clear thing to do: „milch kaufen", „steuer machen", „mama anrufen".
    static let todoVerbs: Set<String> = Set("""
    kaufen einkaufen besorgen holen abholen bestellen bezahlen überweisen anrufen schreiben zurückrufen antworten \
    machen erledigen putzen aufräumen waschen spülen saugen packen ausräumen einräumen reparieren \
    abgeben zurückgeben wegbringen abschicken schicken verschicken ausdrucken drucken unterschreiben ausfüllen \
    kündigen beantragen buchen verlängern abmelden anmelden vorbereiten
    """.split { $0.isWhitespace }.map(String.init))

    /// „milch kaufen" → „Milch kaufen"; nil unless it is clearly something to do.
    static func todo(_ words: [String]) -> String? {
        guard (2...5).contains(words.count), let verb = words.last, todoVerbs.contains(verb), !small.contains(words[0]),
              words.allSatisfy({ w in w.allSatisfy(\.isLetter) }),
              !words.dropLast().contains(where: { blocked.contains($0) || todoVerbs.contains($0) }) else { return nil }
        return title(Array(words.dropLast())) + " " + verb
    }

    /// Parts that say nothing on their own.
    private static let filler: Set<String> = ["bitte", "danke", "dankeschön", "ok", "okay", "ja", "gerne", "gern", "super", "prima", "hallo", "hi", "hey", "donna", "noch", "auch", "dann", "und", "sowie"]
    private static let placeWords: Set<String> = ["in", "im", "bei", "beim", "an", "auf"]
    private static let articles: Set<String> = ["der", "die", "das", "dem", "den"]

    private static let small: Set<String> = ["mit", "für", "beim", "bei", "zum", "zur", "von", "vom", "im", "in", "an", "auf", "und"]

    private static func words(of t: String) -> [String] {
        t.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
    }

    /// „kaffee mit tom" → „Kaffee mit Tom": German nouns and names are written with a capital.
    static func title(_ words: [String]) -> String {
        words.enumerated().map { i, w in
            i > 0 && small.contains(w) ? w : w.prefix(1).uppercased() + w.dropFirst()
        }.joined(separator: " ")
    }

    /// Lower case, one space between tokens, „15 - 20", „15 bis 20 uhr" and „19 uhr" glued together.
    static func normalized(_ text: String) -> String {
        var t = text.lowercased()
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: ";", with: " ")
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " .!\n"))
        t = t.replacing(/(\d)\s*-\s*(\d)/) { "\($0.1)-\($0.2)" }
        t = t.replacing(/(\d{1,2}(?:[:.]\d{2})?)\s*(?:uhr\s*)?bis\s*(\d{1,2}(?:[:.]\d{2})?)\s*uhr/) { "\($0.1)-\($0.2)" }
        t = t.replacing(/(\d)\s+uhr\b/) { "\($0.1)uhr" }
        t = t.replacing(/\s+/, with: " ")
        return t
    }

    // MARK: - Cards

    static func json(_ item: Item) -> String {
        let cal = Calendar.current
        var data: [String: Any]
        switch item {
        case let .event(title, start, end):
            data = ["type": "createEvent", "title": title, "date": DateFormatter.isoDate.string(from: start),
                    "startHour": cal.component(.hour, from: start), "startMinute": cal.component(.minute, from: start),
                    "endHour": cal.component(.hour, from: end), "endMinute": cal.component(.minute, from: end),
                    "isAllDay": false, "isLocked": false]
        case let .task(title, due):
            data = ["type": "createTask", "title": title, "dueDate": DateFormatter.isoDate.string(from: due), "priority": "none"]
        case let .todo(title):
            data = ["type": "createTask", "title": title, "priority": "none"]
        }
        return encode(data)
    }

    /// Several entries on one card: `items` are ordinary proposals, `unread` what was not understood.
    static func batchJSON(items: [String], unread: [String]) -> String {
        encode(["type": "batch", "items": items, "unread": unread])
    }

    static func batch(in json: String?) -> (items: [String], unread: [String])? {
        guard let json, let data = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              data["type"] as? String == "batch", let items = data["items"] as? [String] else { return nil }
        return (items, data["unread"] as? [String] ?? [])
    }

    static func encode(_ data: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: data, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    /// The card's first line.
    static func heading(count: Int) -> String {
        if count == 1 { return "Diesen Eintrag eintragen?" }
        let n = ["", "", "zwei", "drei", "vier", "fünf", "sechs"]
        return "\(count < n.count ? n[count].capitalized : String(count)) Einträge eintragen?"
    }

    // MARK: - What a model's single proposal left out

    /// Entries read on the device that the model's proposal does not cover: clear things to do
    /// become tasks without a date, a place right after an appointment belongs to it, and any other
    /// part with real content is named as not understood. Filler is not. Nothing of a message
    /// disappears without being named.
    static func complement(of proposalJSON: String, text: String, now: Date = Date()) -> (items: [String], unread: [String], place: String?)? {
        guard let data = try? JSONSerialization.jsonObject(with: Data(proposalJSON.utf8)) as? [String: Any],
              ["createEvent", "createTask"].contains(data["type"] as? String ?? ""), let title = data["title"] as? String else { return nil }
        let parts = parts(of: text, now: now)
        guard parts.count >= 2 else { return nil }
        let named = words(of: title.lowercased()).filter { $0.count >= 3 }
        func covers(_ s: String) -> Bool {
            let w = words(of: s.lowercased())
            return named.contains { n in w.contains { $0.count >= 3 && (n.contains($0) || $0.contains(n)) } }
        }
        var items: [String] = []
        var unread: [String] = []
        var place: String?
        var covered = false
        /// What the part before was: the model's own entry, an appointment read here, or neither.
        enum Before { case proposal, event(Int), other }
        var before = Before.other
        for part in parts {
            switch part {
            case .item(let item):
                if !covered, covers(item.title) { covered = true; before = .proposal; continue }
                items.append(json(item))
                if case .event = item { before = .event(items.count - 1) } else { before = .other }
            case .unread(let s):
                if !covered, covers(s) { covered = true; before = .proposal; continue }
                let w = words(of: s)
                defer { before = .other }
                guard w.contains(where: { !filler.contains($0) && $0.count >= 2 }) else { continue }
                // „zahnarzt mi 8:30 in der osterstraße": where the appointment is.
                let tokens = s.split(separator: " ").map(String.init)
                if let first = tokens.first, placeWords.contains(first) {
                    let rest = Array(tokens.dropFirst().drop { articles.contains($0) })
                    if rest.first?.first?.isLetter == true {
                        let where_ = SimpleEntry.title(rest)
                        switch before {
                        case .proposal where data["type"] as? String == "createEvent":
                            if (data["location"] as? String ?? "").isEmpty { place = where_ }
                            continue
                        case .event(let index):
                            items[index] = adding(place: where_, to: items[index])
                            continue
                        default: break
                        }
                    }
                }
                unread.append(s)
            }
        }
        return items.isEmpty && unread.isEmpty && place == nil ? nil : (items, unread, place)
    }

    /// The appointment with its place, if it has none yet.
    static func adding(place: String, to json: String) -> String {
        guard var data = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              data["type"] as? String == "createEvent", (data["location"] as? String ?? "").isEmpty else { return json }
        data["location"] = place
        return encode(data)
    }
}
