import Foundation
import SwiftData

/// Changing what already exists by talking about it: „Verschieb den Zahnarzt auf Freitag".
/// Finds the entry on the device (titles never leave it) and turns an EntryChange into an
/// ordinary proposal that the user confirms.
@MainActor
enum EntryTalk {

    struct Entry {
        let subject: ChatSubject
        var start: Date?
        var minutes: Int?
    }

    struct Proposal {
        let text: String
        let json: String
    }

    // MARK: - Finding the entry

    /// Words that mean „change something that is there". Without one, it is a new entry.
    private static let changeWords = [
        "verschieb", "verleg", "lösch", "absag", "streich", "umbenenn", "später", "früher", "eher", "fällt aus",
        "erledigt", "fertig", "abhak", "geschafft", "verläng", "verkürz", "auslassen", "überspring", "findet nicht statt", "nach hinten", "nach vorn",
        "fängt", "beginnt",
    ]
    /// „das lernen auf 15 uhr schieben", „leg das gym auf morgen", „pack den zahnarzt auf freitag":
    /// moving with an everyday verb (run 3, R3-04). „leg einen termin an" stays new.
    static func isMove(_ t: String) -> Bool {
        t.firstMatch(of: /\b(schieb\w*|leg|lege|legen|pack|packe|packen|setz|setze|setzen|tu|tun|rück|rücke|rücken)\b/) != nil
            && t.firstMatch(of: /\bauf\b/) != nil
            && t.firstMatch(of: /\b(an|ein)\s*[.!]?$/) == nil
            && t.firstMatch(of: /\b(einen?|neue[nrs]?)\b/) == nil
    }
    private static let newEntryStarts = ["termin ", "neu", "trag", "erinner", "aufgabe ", "erstell", "leg ", "plane ", "jeden "]

    static func mentionedEntry(in text: String, modelContext: ModelContext, now: Date = Date()) -> Entry? {
        if case .one(let entry)? = find(in: text, modelContext: modelContext, now: now) { return entry }
        return nil
    }

    /// What a sentence about an existing entry points at (run 2, R2-02).
    enum Found {
        case one(Entry)
        /// „die lernblöcke für bio löschen": every entry that fits, on one card.
        case several([Entry])
        /// Not sure which one: never a guess, DONNA asks.
        case ask(question: String, options: [Entry])
    }

    /// nil = the sentence is not about an existing entry. The title that covers most of the
    /// meaningful words wins; a word that fits another entry, or two that fit equally, mean asking.
    static func find(in text: String, modelContext: ModelContext, now: Date = Date()) -> Found? {
        let t = text.lowercased()
        guard !t.hasSuffix("?"), isMove(t) || !newEntryStarts.contains(where: { t.hasPrefix($0) }) else { return nil }
        guard changeWords.contains(where: { t.contains($0) }) || isMove(t) || t.firstMatch(of: /\bsag\b.*\bab\b/) != nil else { return nil }

        // Events first and soonest first: at equal fit the next one comes first.
        var entries: [(entry: Entry, title: String, series: UUID?)] = []
        let events = ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>(sortBy: [SortDescriptor(\.startTime)]))) ?? [])
            .filter { $0.isAnnual || $0.endTime > now }
        for event in events { entries.append((entry(event), event.title, event.seriesID)) }
        for task in ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []) where task.status == .open { entries.append((entry(task), task.title, nil)) }
        for routine in ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []) where routine.isActive { entries.append((entry(routine), routine.title, nil)) }

        let words = meaningfulWords(in: t)
        let scored = entries.map { item -> (item: (entry: Entry, title: String, series: UUID?), covered: Int, whole: Bool, phrase: Bool) in
            let titleWords = meaningfulWords(in: item.title.lowercased(), keepAll: true)
            let covered = words.filter { w in titleWords.contains { fits(w, $0) } }.count
            let whole = !titleWords.isEmpty && titleWords.allSatisfy { tw in words.contains { fits($0, tw) } }
            return (item, covered, whole, match(title: item.title, in: t) >= 100)
        }.filter { $0.covered > 0 || $0.phrase }
        guard let topCovered = scored.map(\.covered).max() else { return nil }
        // Most words, then the whole title said, then the title as a phrase.
        let rank = { (s: (item: (entry: Entry, title: String, series: UUID?), covered: Int, whole: Bool, phrase: Bool)) in s.covered * 4 + (s.whole ? 2 : 0) + (s.phrase ? 1 : 0) }
        let bestRank = scored.map(rank).max() ?? 0
        let top = scored.filter { rank($0) == bestRank }
        _ = topCovered
        guard let best = top.first else { return nil }

        // A meaningful word the best title does not have.
        let bestWords = meaningfulWords(in: best.item.title.lowercased(), keepAll: true)
        let unmatched = words.filter { w in !bestWords.contains { fits(w, $0) } }
        let action = EntryChange.parse(withoutTitle(text, best.item.title), entryStart: nil, now: now)?.action
        let isPlural = t.firstMatch(of: /\b(alle|sämtliche|beide[n]?)\b/) != nil
            || words.contains { w in ["blöcke", "termine", "einheiten", "zeiten", "einträge", "schichten"].contains { w.hasSuffix($0) } }

        // Same title, several dates: a day said before „auf" picks one, a series means the next one.
        var same = top.filter { $0.item.title.lowercased() == best.item.title.lowercased() }.map(\.item)
        let source = t.range(of: " auf ", options: .backwards).map { String(t[..<$0.lowerBound]) } ?? t
        if same.count > 1, let day = DayWords.hits(in: source, now: now).first?.day {
            let onDay = same.filter { $0.entry.start.map { Calendar.current.isDate($0, inSameDayAs: day) } == true }
            if !onDay.isEmpty { same = onDay }
        }
        let distinctTitles = Set(top.map { $0.item.title.lowercased() })

        if isPlural, action == .delete, unmatched.isEmpty {
            let all = top.map(\.item.entry).filter { $0.subject.kind != .routine }
            if all.count > 1 { return .several(all) }
        }
        if distinctTitles.count > 1 {
            let options = top.reduce(into: [Entry]()) { list, s in
                if !list.contains(where: { $0.subject.title.lowercased() == s.item.title.lowercased() }) { list.append(s.item.entry) }
            }
            return .ask(question: "Welchen Eintrag meinst du?", options: Array(options.prefix(4)))
        }
        if same.count > 1, Set(same.map { $0.series }).count > 1 || same.first?.series == nil {
            return .ask(question: "„\(best.item.title)“ steht mehrmals im Plan. Welchen meinst du?", options: Array(same.map(\.entry).prefix(4)))
        }
        let chosen = same.first?.entry ?? best.item.entry
        if let word = unmatched.first {
            // Does the word belong to another entry? Then it is not clear which one is meant.
            if let other = scored.first(where: { s in s.item.title.lowercased() != best.item.title.lowercased()
                && meaningfulWords(in: s.item.title.lowercased(), keepAll: true).contains { fits(word, $0) } }) {
                return .ask(question: "Welchen Eintrag meinst du?", options: [chosen, other.item.entry])
            }
            return .ask(question: "Zu „\(word)“ finde ich keinen Eintrag. Meinst du \(label(chosen, long: true))?", options: [chosen])
        }
        return .one(chosen)
    }

    /// How an entry is named on a button and in a question.
    static func label(_ entry: Entry, long: Bool = false) -> String {
        guard entry.subject.kind == .event, let start = entry.start else { return "„\(entry.subject.title)“" }
        let style = long ? Self.style.weekday(.wide).day().month(.wide) : Self.style.weekday(.abbreviated).day().month(.defaultDigits)
        let wholeDay = Calendar.current.startOfDay(for: start) == start && (entry.minutes ?? 0) >= 23 * 60
        return "„\(entry.subject.title)“ am \(start.formatted(style))\(wholeDay ? "" : ", \(clock(start)) Uhr")"
    }

    /// The answer to „Welchen meinst du?": a button, a day, a time or a word of the title. nil = something else.
    static func pick(_ answer: String, from options: [Entry], now: Date = Date()) -> Entry? {
        let t = answer.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = options.first(where: { label($0).lowercased() == t || label($0, long: true).lowercased() == t }) { return exact }
        if options.count == 1, ["ja", "genau", "ja genau", "ja, genau", "richtig", "den", "die", "das", "ja bitte", "ja, bitte"].contains(t.trimmingCharacters(in: CharacterSet(charactersIn: ".!"))) { return options[0] }
        var picked = options
        if let day = DayWords.single(in: t, now: now) {
            picked = picked.filter { $0.start.map { Calendar.current.isDate($0, inSameDayAs: day) } == true }
        } else if let (h, _) = EntryChange.time(in: t) {
            picked = picked.filter { $0.start.map { Calendar.current.component(.hour, from: $0) == h } == true }
        } else {
            let words = meaningfulWords(in: t)
            picked = words.isEmpty ? [] : picked.filter { e in words.allSatisfy { w in meaningfulWords(in: e.subject.title.lowercased(), keepAll: true).contains { fits(w, $0) } } }
        }
        return picked.count == 1 ? picked[0] : nil
    }

    /// Several entries on one card, each with its own line; one undo for all.
    static func deleteAll(_ entries: [Entry]) -> Proposal? {
        let lines: [String] = entries.compactMap { e in
            let json: [String: Any]
            switch e.subject.kind {
            case .event: json = ["type": "deleteEvent", "eventID": e.subject.id.uuidString, "lineText": "\(label(e, long: true)) löschen"]
            case .task:  json = ["type": "deleteTask", "taskID": e.subject.id.uuidString, "lineText": "Aufgabe „\(e.subject.title)“ löschen"]
            case .routine: return nil
            }
            return (try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) }
        }
        guard lines.count == entries.count, !lines.isEmpty else { return nil }
        return Proposal(text: "Diese \(lines.count) Einträge löschen?", json: SimpleEntry.batchJSON(items: lines, unread: []))
    }

    // MARK: - Words

    /// Words that say nothing about which entry: small words, verbs of changing, days and times.
    private static let noise: Set<String> = Set("""
    der die das den dem des ein eine einen einem einer eines kein keine mein meine meinen meinem meiner dein deine unser unsere \
    und oder aber auch noch schon doch mal nur erst wieder dann also bitte danke gerne gern ganz eigentlich leider jetzt gleich sofort lieber \
    ich du er sie es wir ihr mir mich dir dich uns kannst könntest kann können würdest würde soll sollte sollst muss musst darf will möchte \
    für von vom auf mit bei beim zum zur fürs ins im am um an aus ab bis nach vor über unter statt anstatt gegen zu zwischen \
    ist sind war waren wird werden hat haben habe hab sein bin gibt geht gehen machen mach mache tu tun nimm nehmen trag leg lege schieb setz sag sage sagen \
    schiebe schieben legen packen pack packe setze setzen rück rücke rücken tauschen tausch verschoben geschoben gelegt gepackt gesetzt \
    heute morgen übermorgen gestern montag dienstag mittwoch donnerstag freitag samstag sonnabend sonntag \
    januar februar märz april mai juni juli august september oktober november dezember \
    uhr stunde stunden minute minuten min std halbe halben halb viertel tag tage tagen woche wochen monat abend abends morgens mittag mittags \
    nachmittag nachmittags vormittag vormittags früh spät später früher eher hinten vorne vorn nächste nächsten nächster kommenden diese diesen dieser dieses \
    heutige heutigen morgige morgigen alle alles sämtliche beide beiden ach nee nein okay hey hallo bitteschön \
    termin termine eintrag einträge aufgabe aufgaben routine routinen sache sachen ding \
    zwei drei vier fünf sechs sieben acht neun zehn elf zwölf
    """.split { $0.isWhitespace }.map(String.init))
    private static let verbStems = ["verschieb", "verschob", "verleg", "lösch", "gelösch", "absag", "abgesag", "streich", "gestrich", "umbenenn", "benenn",
                                    "erledig", "fertig", "abhak", "geschafft", "verläng", "verkürz", "kürz", "auslass", "überspring", "entfern",
                                    "findet", "stattfind", "fällt", "ausfall", "aufschieb", "abbrech", "fängt", "beginnt", "startet", "anfang"]

    /// The words of a text that could name an entry. `keepAll` keeps small title words („Bio").
    static func meaningfulWords(in text: String, keepAll: Bool = false) -> [String] {
        text.components(separatedBy: CharacterSet.letters.inverted)
            .filter { w in w.count >= 3 && !noise.contains(w) && !verbStems.contains { w.hasPrefix($0) } && (keepAll || w.count >= 3) }
    }

    /// „lernblöcke" fits „lernen", „zahnarzttermin" fits „zahnarzt", „bio" only „bio".
    static func fits(_ word: String, _ titleWord: String) -> Bool {
        if word == titleWord { return true }
        let short = min(word.count, titleWord.count)
        guard short >= 4 else { return false }
        if word.hasPrefix(titleWord) || titleWord.hasPrefix(word) { return true }
        // German compounds end in what they are: a „Nachtschicht" is a „Schicht".
        if short >= 5, word.hasSuffix(titleWord) || titleWord.hasSuffix(word) { return true }
        let common = zip(word, titleWord).prefix { $0 == $1 }.count
        return common >= 4 && Double(common) >= 0.6 * Double(short)
    }

    static func entry(for subject: ChatSubject, modelContext: ModelContext) -> Entry? {
        switch subject.kind {
        case .event:   return ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []).first { $0.id == subject.id }.map(entry)
        case .task:    return ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []).first { $0.id == subject.id }.map(entry)
        case .routine: return ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []).first { $0.id == subject.id }.map(entry)
        }
    }

    private static func entry(_ e: CalendarEvent) -> Entry {
        Entry(subject: ChatSubject(kind: .event, id: e.id, title: e.title), start: e.startTime, minutes: Int(e.endTime.timeIntervalSince(e.startTime) / 60))
    }
    private static func entry(_ t: DONNATask) -> Entry { Entry(subject: ChatSubject(kind: .task, id: t.id, title: t.title), start: t.dueDate, minutes: nil) }
    private static func entry(_ r: Routine) -> Entry { Entry(subject: ChatSubject(kind: .routine, id: r.id, title: r.title), start: r.preferredTimeOfDay, minutes: r.durationMinutes) }

    /// Whole title beats single words; short and generic words do not count.
    static func match(title: String, in text: String) -> Int {
        let full = title.lowercased().trimmingCharacters(in: .whitespaces)
        guard !full.isEmpty else { return 0 }
        if text.contains(full) { return 100 + full.count }
        let generic: Set<String> = ["termin", "aufgabe", "routine", "morgen", "heute", "machen", "stunde", "mein", "meine", "einen", "eine"]
        return full.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 4 && !generic.contains($0) && text.contains($0) }
            .map(\.count).max() ?? 0
    }

    /// The title can contain anything („Morgenlauf", „Film 20 Uhr"), so it is taken out first.
    static func withoutTitle(_ text: String, _ title: String) -> String {
        text.replacingOccurrences(of: title, with: " ", options: .caseInsensitive)
    }

    static func change(in text: String, for entry: Entry, now: Date = Date()) -> EntryChange? {
        EntryChange.parse(withoutTitle(text, entry.subject.title), entryStart: entry.start, now: now)
    }

    static func askModel(_ text: String, for entry: Entry, model: AssistantModel = ModelChoice.entryChange) async throws -> EntryChange? {
        let request = EntryChange.request(text: withoutTitle(text, entry.subject.title), kind: entry.subject.kind,
                                          start: entry.start, durationMinutes: entry.minutes)
        return EntryChange(answer: try await model.answerObject(request))
    }

    static func quickReplies(for kind: ChatSubject.Kind) -> [String] {
        switch kind {
        case .event:   return ["Auf morgen", "Eine Stunde später", "Absagen"]
        case .task:    return ["Erledigt", "Auf morgen", "Löschen"]
        case .routine: return ["Erledigt", "Heute auslassen", "Eine Stunde später"]
        }
    }

    static func help(for title: String) -> String {
        "Was soll ich bei „\(title)“ ändern? Zum Beispiel „auf Freitag 15 Uhr“, „eine Stunde später“ oder „löschen“."
    }

    /// „verschieb das lernen auf morgen" when the routine has no open entry today any more:
    /// said on the device, instead of handing the sentence to a model that cannot do more.
    static func nothingToday(_ change: EntryChange, for subject: ChatSubject, modelContext: ModelContext, now: Date = Date()) -> String? {
        guard subject.kind == .routine, change.action != .delete || change.day != nil, change.action != .rename, change.action != .other,
              change.action != .move || change.day != nil || change.shiftMinutes != nil || (change.sourceDay != nil && change.hour != nil),
              let routine = ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []).first(where: { $0.id == subject.id }) else { return nil }
        let cal = Calendar.current
        let leaving = change.action == .delete || change.action == .skip
        let onDay = leaving ? change.day ?? now : change.action == .move ? change.sourceDay ?? now : now
        guard !routine.occurrences.contains(where: { $0.status == .scheduled && cal.isDate($0.scheduledDate, inSameDayAs: onDay) }) else { return nil }
        let next = routine.occurrences.filter { $0.status == .scheduled && $0.scheduledDate > now }.min { $0.scheduledDate < $1.scheduledDate }
        let when = next.map { occ in
            " Als Nächstes steht es am \(day(occ.scheduledDate))\(NotificationPlanner.hasTime(occ) ? " um \(clock(occ.scheduledDate)) Uhr" : "") an."
        } ?? ""
        let phrase = dayPhrase(onDay, now: now)
        if leaving { return "„\(routine.title)“ steht \(phrase) nicht offen im Plan, da gibt es nichts auszulassen. Die Routine selbst bleibt.\(when)" }
        return "„\(routine.title)“ steht \(phrase) nicht mehr offen im Plan, da gibt es nichts zu verschieben.\(when)"
    }

    // MARK: - Proposal

    /// nil if the change makes no sense for this entry.
    static func proposal(_ change: EntryChange, for subject: ChatSubject, modelContext: ModelContext, now: Date = Date()) -> Proposal? {
        switch subject.kind {
        case .event:
            guard let event = ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []).first(where: { $0.id == subject.id }) else { return nil }
            return proposal(change, event: event)
        case .task:
            guard let task = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []).first(where: { $0.id == subject.id }) else { return nil }
            return proposal(change, task: task, now: now)
        case .routine:
            guard let routine = ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []).first(where: { $0.id == subject.id }) else { return nil }
            return proposal(change, routine: routine, now: now)
        }
    }

    private static func make(_ text: String, _ json: [String: Any]) -> Proposal? {
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]) else { return nil }
        return Proposal(text: text, json: String(decoding: data, as: UTF8.self))
    }

    private static func proposal(_ c: EntryChange, event: CalendarEvent) -> Proposal? {
        let cal = Calendar.current
        let series = event.seriesID != nil ? " Das betrifft nur diesen einen Termin der Serie." : ""
        switch c.action {
        case .delete, .skip:
            let fixed = event.isLocked && !event.isAnnual ? " Er ist als fest markiert." : ""
            return make("„\(event.title)“ am \(day(event.startTime)) löschen?\(fixed)\(series)", ["type": "deleteEvent", "eventID": event.id.uuidString])
        case .complete, .other:
            return nil
        case .move, .rename:
            let wholeDay = (event.isAnnual || event.spansWholeDay) && c.hour == nil
            let length = event.spansWholeDay ? 60 : Int(event.endTime.timeIntervalSince(event.startTime) / 60)
            guard let start = moved(event.startTime, by: c) else { return nil }
            // „fängt erst um 23 an": the end stays where it was.
            let kept = c.keepsEnd && event.endTime > start ? Int(event.endTime.timeIntervalSince(start) / 60) : nil
            let end = start.addingTimeInterval(TimeInterval((c.durationMinutes ?? kept ?? length) * 60))
            let title = c.title ?? event.title
            let s = cal.dateComponents([.hour, .minute], from: start)
            // An end before the start means the next day (see buildCommand).
            let e = cal.dateComponents([.hour, .minute], from: end)
            var json: [String: Any] = [
                "type": "updateEvent", "eventID": event.id.uuidString, "title": title,
                "date": DateFormatter.isoDate.string(from: start), "isAllDay": wholeDay, "isAnnual": event.isAnnual,
                "startHour": s.hour ?? 0, "startMinute": s.minute ?? 0, "endHour": e.hour ?? 23, "endMinute": e.minute ?? 59,
                "prepMinutes": event.prepTimeMinutes ?? 0,
            ]
            var until = ""
            if wholeDay, event.isMultiDay {
                let days = cal.dateComponents([.day], from: event.startTime, to: cal.startOfDay(for: event.endTime)).day ?? 0
                let last = cal.date(byAdding: .day, value: days, to: start) ?? start
                json["endDate"] = DateFormatter.isoDate.string(from: last)
                until = " bis \(day(last))"
            }
            if c.action == .rename { return make("„\(event.title)“ in „\(title)“ umbenennen?", json) }
            let when = wholeDay ? day(start) + until : "\(day(start)), \(clock(start))–\(String(format: "%02d:%02d", e.hour ?? 23, e.minute ?? 59)) Uhr"
            let fixed = event.isLocked && !event.isAnnual ? " Er ist als fest markiert." : ""
            return make("„\(title)“ verschieben auf \(when)?\(fixed)\(series)", json)
        }
    }

    private static func proposal(_ c: EntryChange, task: DONNATask, now: Date) -> Proposal? {
        let cal = Calendar.current
        let id = task.id.uuidString
        switch c.action {
        case .delete:   return make("Aufgabe „\(task.title)“ löschen?", ["type": "deleteTask", "taskID": id])
        case .complete: return make("Aufgabe „\(task.title)“ als erledigt markieren?", ["type": "completeTask", "taskID": id])
        case .skip, .other: return nil
        case .move, .rename:
            var json: [String: Any] = ["type": "updateTask", "taskID": id, "title": c.title ?? task.title]
            var due = task.dueDate
            var timed = task.dueTimeIncluded
            if c.action == .move {
                guard c.day != nil || c.hour != nil || c.shiftMinutes != nil else { return nil }
                // Without a date so far, „um 15 Uhr" means the next 15:00.
                due = moved(task.dueDate ?? (c.hour == nil ? cal.startOfDay(for: now) : now), by: c)
                if task.dueDate == nil, c.day == nil, let d = due, d < now { due = cal.date(byAdding: .day, value: 1, to: d) }
                timed = timed || c.hour != nil || abs(c.shiftMinutes ?? 1440) < 1440
            }
            if let due {
                json["dueDate"] = DateFormatter.isoDate.string(from: due)
                if timed {
                    json["dueHour"] = cal.component(.hour, from: due)
                    json["dueMinute"] = cal.component(.minute, from: due)
                }
            }
            if let title = c.title { return make("Aufgabe „\(task.title)“ in „\(title)“ umbenennen?", json) }
            guard let due else { return nil }
            return make("Aufgabe „\(task.title)“ verschieben auf \(day(due))\(timed ? ", \(clock(due)) Uhr" : "")?", json)
        }
    }

    private static func proposal(_ c: EntryChange, routine: Routine, now: Date) -> Proposal? {
        let cal = Calendar.current
        // „das lernen heute auf 15 uhr": the entry of the day said before „auf" (run 3, R3-04).
        let onDay = c.action == .move ? c.sourceDay ?? now : c.day ?? now
        let today = routine.occurrences.first { $0.status == .scheduled && cal.isDate($0.scheduledDate, inSameDayAs: onDay) }
        let id = routine.id.uuidString
        switch c.action {
        case .delete where c.day == nil:
            // Only a sentence without a day deletes the routine, and the card says what is lost (run 3, R3-03).
            return make("Routine „\(routine.title)“ ganz löschen? Damit sind alle geplanten Tage und der bisherige Verlauf weg. Nur für einen Tag geht es mit „\(routine.title) heute auslassen“.",
                        ["type": "deleteRoutine", "routineID": id])
        case .delete:
            // „lösch das laufen heute": that day only, the routine stays.
            return today.flatMap { make("„\(routine.title)“ \(dayPhrase(onDay, now: now)) auslassen? Die Routine selbst bleibt.", ["type": "skipOccurrence", "occurrenceID": $0.id.uuidString]) }
        case .complete:
            return today.flatMap { make("„\(routine.title)“ für heute als erledigt markieren?", ["type": "completeOccurrence", "occurrenceID": $0.id.uuidString]) }
        case .skip:
            return today.flatMap { make("„\(routine.title)“ \(dayPhrase(onDay, now: now)) auslassen?", ["type": "skipOccurrence", "occurrenceID": $0.id.uuidString]) }
        case .other:
            return nil
        case .rename:
            return c.title.flatMap { make("Routine „\(routine.title)“ in „\($0)“ umbenennen?", ["type": "updateRoutine", "routineID": id, "routineTitle": routine.title, "newTitle": $0]) }
        case .move:
            if routine.isFlexible, c.hour != nil {
                // „Gym morgen um 18 Uhr": the time for one day, the routine stays open.
                let next = routine.occurrences.filter { $0.status == .scheduled && $0.scheduledDate >= cal.startOfDay(for: now) }.sorted { $0.scheduledDate < $1.scheduledDate }
                guard let occ = c.day.map({ day in next.first { cal.isDate($0.scheduledDate, inSameDayAs: day) } }) ?? next.first,
                      let start = moved(occ.scheduledDate, by: c) else { return nil }
                return make("„\(routine.title)“ am \(day(start)) um \(clock(start)) Uhr?", [
                    "type": "moveOccurrence", "occurrenceID": occ.id.uuidString, "date": DateFormatter.isoDate.string(from: start),
                    "startHour": cal.component(.hour, from: start), "startMinute": cal.component(.minute, from: start),
                ])
            }
            if c.day != nil || c.shiftMinutes != nil || (c.sourceDay != nil && c.hour != nil) {
                // A day or „eine Stunde später" is about today's entry, not about the routine.
                guard let today, NotificationPlanner.hasTime(today) || c.hour != nil, let start = moved(today.scheduledDate, by: c) else { return nil }
                if c.hour == nil, let already = alreadyPlanned(routine, on: start, besides: today) {
                    return extraBlock(today, already: already, routine: routine, wanted: start, now: now)
                }
                return make("„\(routine.title)“ nur diesmal auf \(day(start)), \(clock(start)) Uhr legen?", [
                    "type": "moveOccurrence", "occurrenceID": today.id.uuidString, "date": DateFormatter.isoDate.string(from: start),
                    "startHour": cal.component(.hour, from: start), "startMinute": cal.component(.minute, from: start),
                ])
            }
            var json: [String: Any] = ["type": "updateRoutine", "routineID": id, "routineTitle": routine.title,
                                       "durationMinutes": c.durationMinutes ?? routine.durationMinutes]
            let hour = c.hour ?? routine.preferredTimeOfDay.map { cal.component(.hour, from: $0) }
            let minute = c.hour != nil ? c.minute ?? 0 : routine.preferredTimeOfDay.map { cal.component(.minute, from: $0) } ?? 0
            if let hour { json["preferredTimeHour"] = hour; json["preferredTimeMinute"] = minute }
            let what = c.hour != nil ? "um \(String(format: "%02d:%02d", c.hour!, minute)) Uhr" : "\(c.durationMinutes ?? routine.durationMinutes) Minuten"
            return make("Routine „\(routine.title)“ künftig \(what)?", json)
        }
    }

    /// The same routine already has an entry on the day the block should move to.
    private static func alreadyPlanned(_ routine: Routine, on day: Date, besides occ: RoutineOccurrence) -> RoutineOccurrence? {
        let cal = Calendar.current
        guard !cal.isDate(day, inSameDayAs: occ.scheduledDate) else { return nil }
        return routine.occurrences.filter { $0.id != occ.id && $0.status == .scheduled && cal.isDate($0.scheduledDate, inSameDayAs: day) }
            .min { $0.scheduledDate < $1.scheduledDate }
    }

    /// „Morgen lernst du schon um 18:00. Den Block von heute zusätzlich um 15:00?" with a time that is
    /// really free that day. Nothing free: only skipping today is offered. The card's second button
    /// („Heute einfach auslassen", see `InteractionOrchestrator.alternative`) skips today instead.
    private static func extraBlock(_ today: RoutineOccurrence, already: RoutineOccurrence, routine: Routine, wanted: Date, now: Date) -> Proposal? {
        let cal = Calendar.current
        let dayWord = cal.isDate(wanted, inSameDayAs: cal.date(byAdding: .day, value: 1, to: now) ?? now) ? "Morgen" : "Am \(day(wanted))"
        let time = NotificationPlanner.hasTime(already) ? " um \(clock(already.scheduledDate))" : ""
        let said = routine.category == .learning && routine.title.lowercased().hasPrefix("lern")
            ? "\(dayWord) lernst du schon\(time)."
            : "\(dayWord) steht „\(routine.title)“ schon\(time) an."
        let free = routine.modelContext.map { FlexibleTime.slots(for: today, on: wanted, everyHalfHour: true, modelContext: $0, now: now) } ?? []
        guard let slot = free.min(by: { abs($0.timeIntervalSince(wanted)) < abs($1.timeIntervalSince(wanted)) }) else {
            return make("\(said) Daneben ist an dem Tag nichts mehr frei. „\(routine.title)“ heute auslassen?",
                        ["type": "skipOccurrence", "occurrenceID": today.id.uuidString])
        }
        return make("\(said) Den Block von heute zusätzlich um \(clock(slot))?", [
            "type": "moveOccurrence", "occurrenceID": today.id.uuidString, "date": DateFormatter.isoDate.string(from: slot),
            "startHour": cal.component(.hour, from: slot), "startMinute": cal.component(.minute, from: slot), "extraBlock": true,
        ])
    }

    private static func moved(_ date: Date, by c: EntryChange) -> Date? {
        let cal = Calendar.current
        if let shift = c.shiftMinutes {
            // Whole days by calendar, so the clock time survives daylight saving changes.
            return shift % 1440 == 0 ? cal.date(byAdding: .day, value: shift / 1440, to: date) : cal.date(byAdding: .minute, value: shift, to: date)
        }
        let hour = c.hour ?? cal.component(.hour, from: date)
        let minute = c.hour != nil ? c.minute ?? 0 : cal.component(.minute, from: date)
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: c.day ?? date)
    }

    /// „heute", „morgen", „am Freitag, 8. Januar".
    static func dayPhrase(_ date: Date, now: Date) -> String {
        let cal = Calendar.current
        if cal.isDate(date, inSameDayAs: now) { return "heute" }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: tomorrow) { return "morgen" }
        return "am \(day(date))"
    }

    private static func day(_ date: Date) -> String { date.formatted(style.weekday(.wide).day().month(.wide)) }
    private static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    private static let style = Date.FormatStyle(locale: Locale(identifier: "de_DE"))
}
