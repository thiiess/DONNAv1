import Foundation
import SwiftData

/// „hab do doch keine schicht, dafür fr 15-20" (run 1, R1-03): an entry does not take place on
/// one day but on another. Read on the device. One match → ONE card that moves it; several →
/// DONNA asks which; none → she says so and offers the new one. Never „Das kann ich nicht."
@MainActor
enum SwapTalk {
    enum Reading {
        case card(text: String, json: String)
        case ask(question: String, options: [String], pending: Pending)
        case say(String)
    }

    /// The new time as said: a day and/or a clock time, with or without an end.
    struct NewTime: Equatable {
        var day: Date?
        var hour: Int?
        var minute = 0
        var endHour: Int?
        var endMinute = 0
    }

    /// Waiting for „welche?" to be answered.
    struct Pending {
        let word: String
        let options: [(label: String, id: UUID)]
        let new: NewTime
    }

    static func read(_ text: String, modelContext: ModelContext, now: Date = .now) -> Reading? {
        let t = text.lowercased()
        guard let split = t.firstMatch(of: /\b(dafür|stattdessen|statt\s+dessen|sondern|aber)\b/) else { return nil }
        let before = String(t[..<split.range.lowerBound]), after = String(t[split.range.upperBound...])
        guard let word = cancelled(in: before) else { return nil }
        let new = newTime(in: after, now: now)
        guard new.day != nil || new.hour != nil else { return nil }
        // „keine vorlesung, aber um 15 uhr zahnarzt": something else takes its place. The old
        // entry is never moved: it goes for that day and the new one is added (last fixes, part 3).
        if let other = newThing(in: after, instead: word) {
            return instead(of: word, before: before, new: new, title: other, modelContext: modelContext, now: now)
        }

        let candidates = matches(word, in: before, modelContext: modelContext, now: now)
        let name = word.prefix(1).uppercased() + word.dropFirst()
        switch candidates.count {
        case 1:
            return card(moving: candidates[0], to: new)
        case 0:
            let nowhere = DayWords.hits(in: before, now: now).first.map { " am \(weekday($0.day))" } ?? ""
            guard let day = new.day, let hour = new.hour else {
                return .say("Eine „\(name)“\(nowhere) finde ich nicht. Sag mir Tag und Uhrzeit, dann trage ich sie neu ein.")
            }
            let endHour = new.endHour ?? (hour + 1) % 24
            let json: [String: Any] = ["type": "createEvent", "title": name, "date": DateFormatter.isoDate.string(from: day),
                                       "startHour": hour, "startMinute": new.minute, "endHour": endHour, "endMinute": new.endHour == nil ? new.minute : new.endMinute,
                                       "isAllDay": false, "isLocked": false, "isAnnual": false]
            guard let out = encode(json), let summary = ProposalDraft(json: out)?.summary else { return nil }
            return .card(text: "Eine „\(name)“\(nowhere) finde ich nicht. Neu eintragen? \(summary)", json: out)
        default:
            let options = candidates.prefix(4).map { (label: "\(weekday($0.startTime)) \(clock($0.startTime))", id: $0.id) }
            return .ask(question: "Welche „\(name)“ meinst du?", options: options.map(\.label),
                        pending: Pending(word: word, options: options, new: new))
        }
    }

    /// The answer to „Welche … meinst du?": a button label, a day or a clock time. nil = something else.
    static func resolve(_ text: String, pending: Pending, modelContext: ModelContext, now: Date = .now) -> Reading? {
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let events = ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? [])
        let options = pending.options.compactMap { option in events.first { $0.id == option.id }.map { (option.label, $0) } }
        var picked = options.filter { $0.0.lowercased() == t }
        if picked.isEmpty, let day = DayWords.single(in: t, now: now) {
            picked = options.filter { Calendar.current.isDate($0.1.startTime, inSameDayAs: day) || Calendar.current.isDate($0.1.startTime, inSameDayAs: day.addingTimeInterval(-7 * 86_400)) }
        }
        if picked.isEmpty, let (h, _) = EntryChange.time(in: t) {
            picked = options.filter { Calendar.current.component(.hour, from: $0.1.startTime) == h }
        }
        guard picked.count == 1 else { return nil }
        return card(moving: picked[0].1, to: pending.new)
    }

    // MARK: - Something else instead

    /// Words that say nothing about what happens: times, days, „ich geh", „lieber".
    private static let notAThing: Set<String> = Set("""
    um uhr am ab bis von vom dann dafür stattdessen statt dessen ich hab habe habs hab's ein eine einen gehe geh gehen gehts mache mach machen ins zum zur in im den die das der \
    noch lieber termin wieder auch ja doch mal es schon zu und so gegen ca etwa halb viertel heute morgen übermorgen abends morgens mittags nachmittags vormittags früh spät \
    montag dienstag mittwoch donnerstag freitag samstag sonntag sonnabend mo di mi do fr sa so nächsten nächste kommenden diesen
    """.split { $0.isWhitespace }.map(String.init))

    /// The title of what comes instead, if the second half names something other than the cancelled entry.
    static func newThing(in after: String, instead word: String) -> String? {
        let words = after.components(separatedBy: CharacterSet.letters.inverted).filter { $0.count >= 2 && !notAThing.contains($0) }
        guard !words.isEmpty, words.count <= 3, !words.contains(where: { $0.contains(word) || word.contains($0) }) else { return nil }
        return SimpleEntry.title(words)
    }

    /// One card: the old entry goes for that day (an appointment is removed, a routine skipped) and
    /// the new one is added. Old one not found: only the new one.
    private static func instead(of word: String, before: String, new: NewTime, title: String, modelContext: ModelContext, now: Date) -> Reading? {
        let cal = Calendar.current
        let named = DayWords.hits(in: before, now: now).first?.day
        let day = new.day ?? named ?? cal.startOfDay(for: now)
        guard let hour = new.hour, let start = cal.date(bySettingHour: hour, minute: new.minute, second: 0, of: day) else { return nil }
        var end = start.addingTimeInterval(3600)
        if let eh = new.endHour, let e = cal.date(bySettingHour: eh, minute: new.endMinute, second: 0, of: day) {
            end = e <= start ? cal.date(byAdding: .day, value: 1, to: e) ?? e : e
        }
        let create = SimpleEntry.json(.event(title, start, end))
        let oldDay = named ?? day
        let events = matches(word, in: before, modelContext: modelContext, now: now).filter { $0.occurs(on: oldDay) }
        let entries = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).filter {
            $0.status == .scheduled && cal.isDate($0.scheduledDate, inSameDayAs: oldDay)
                && (EntryTalk.match(title: $0.title, in: word) > 0 || $0.title.lowercased().contains(word))
        }
        var remove: String?
        let name: String
        if events.count == 1, entries.isEmpty, let event = events.first {
            name = event.title
            remove = SimpleEntry.encode(["type": "deleteEvent", "eventID": event.id.uuidString,
                                         "lineText": "„\(event.title)“ am \(longDay(event.startTime)) streichen"])
        } else if entries.count == 1, events.isEmpty, let occ = entries.first {
            name = occ.title
            let when = cal.isDateInToday(occ.scheduledDate) ? "heute" : "am \(longDay(occ.scheduledDate))"
            remove = SimpleEntry.encode(["type": "skipOccurrence", "occurrenceID": occ.id.uuidString, "lineText": "„\(occ.title)“ \(when) auslassen"])
        } else {
            name = word.prefix(1).uppercased() + word.dropFirst()
        }
        guard let remove else {
            // Not found (or not clear which): only the new one, never a guess at the old one.
            guard let summary = ProposalDraft(json: create)?.summary else { return nil }
            return .card(text: summary, json: create)
        }
        return .card(text: "Statt „\(name)“ lieber „\(title)“?", json: SimpleEntry.batchJSON(items: [remove, create], unread: []))
    }

    // MARK: - Reading

    /// „keine schicht", „kein training", „die schicht fällt aus".
    private static func cancelled(in t: String) -> String? {
        let skip: Set<String> = ["zeit", "lust", "ahnung", "problem", "plan", "sorge", "stress"]
        if let m = t.firstMatch(of: /\bkeine?[nmrs]?\s+([a-zäöüß]{3,})/), !skip.contains(String(m.1)) { return String(m.1) }
        if let m = t.firstMatch(of: /\b([a-zäöüß]{4,})\s+(?:\w+\s+)?(?:fällt|entfällt)\b/) { return String(m.1) }
        if let m = t.firstMatch(of: /\bnicht\s+(?:zum|zur|ins|in\s+die|in\s+den)\s+([a-zäöüß]{3,})/) { return String(m.1) }
        return nil
    }

    private static func newTime(in t: String, now: Date) -> NewTime {
        var new = NewTime()
        if let hit = DayWords.hits(in: t, now: now).first { new.day = hit.day }
        if let m = t.firstMatch(of: /\b([01]?\d|2[0-3])(?:[:.]([0-5]\d))?\s*(?:uhr\s*)?(?:-|–|bis)\s*([01]?\d|2[0-4])(?:[:.]([0-5]\d))?\b/),
           let h = Int(m.1), let e = Int(m.3) {
            new.hour = h; new.minute = m.2.flatMap { Int($0) } ?? 0
            new.endHour = e % 24; new.endMinute = m.4.flatMap { Int($0) } ?? 0
        } else if let (h, minute) = EntryChange.time(in: t) {
            new.hour = h; new.minute = minute
        }
        return new
    }

    /// Events with the word in their title on the day the sentence names (a weekday said on that
    /// weekday also means today), otherwise the coming two weeks; soonest first.
    private static func matches(_ word: String, in text: String, modelContext: ModelContext, now: Date) -> [CalendarEvent] {
        let cal = Calendar.current
        let hits = DayWords.hits(in: text, now: now)
        var days = hits.map(\.day)
        for hit in hits where hit.isWeekday {
            if let lastWeek = cal.date(byAdding: .day, value: -7, to: hit.day), cal.isDate(lastWeek, inSameDayAs: now) { days.append(lastWeek) }
        }
        let horizon = now.addingTimeInterval(14 * 86_400)
        return ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>(sortBy: [SortDescriptor(\.startTime)]))) ?? [])
            .filter { event in
                guard event.endTime > now, EntryTalk.match(title: event.title, in: word) > 0 || event.title.lowercased().contains(word) else { return false }
                return days.isEmpty ? event.startTime < horizon : days.contains { event.occurs(on: $0) }
            }
    }

    // MARK: - The card

    private static func card(moving event: CalendarEvent, to new: NewTime) -> Reading? {
        let cal = Calendar.current
        let length = max(15, Int(event.endTime.timeIntervalSince(event.startTime) / 60))
        let day = new.day ?? cal.startOfDay(for: event.startTime)
        let hour = new.hour ?? cal.component(.hour, from: event.startTime)
        let minute = new.hour != nil ? new.minute : cal.component(.minute, from: event.startTime)
        guard let start = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { return nil }
        let end: Date
        if let eh = new.endHour, let e = cal.date(bySettingHour: eh, minute: new.endMinute, second: 0, of: day) {
            end = e <= start ? cal.date(byAdding: .day, value: 1, to: e) ?? e : e
        } else {
            end = start.addingTimeInterval(TimeInterval(length * 60))
        }
        let json: [String: Any] = [
            "type": "updateEvent", "eventID": event.id.uuidString, "title": event.title,
            "date": DateFormatter.isoDate.string(from: start), "isAllDay": false, "isAnnual": false,
            "startHour": hour, "startMinute": minute,
            "endHour": cal.component(.hour, from: end), "endMinute": cal.component(.minute, from: end),
            "prepMinutes": event.prepTimeMinutes ?? 0,
        ]
        guard let out = encode(json) else { return nil }
        let series = event.seriesID != nil ? " Das betrifft nur diesen einen Termin der Serie." : ""
        let fixed = event.isLocked ? " Er ist als fest markiert." : ""
        return .card(text: "„\(event.title)“ von \(weekday(event.startTime)), \(clock(event.startTime)) Uhr auf \(longDay(start)), \(clock(start))–\(clock(end)) Uhr verschieben?\(fixed)\(series)", json: out)
    }

    private static func encode(_ json: [String: Any]) -> String? {
        (try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) }
    }

    private static let style = Date.FormatStyle(locale: Locale(identifier: "de_DE"))
    private static func weekday(_ date: Date) -> String { date.formatted(style.weekday(.wide)) }
    private static func longDay(_ date: Date) -> String { date.formatted(style.weekday(.wide).day().month(.wide)) }
    private static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
