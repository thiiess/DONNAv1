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
    ]
    private static let newEntryStarts = ["termin ", "neu", "trag", "erinner", "aufgabe ", "erstell", "leg ", "plane ", "jeden "]

    static func mentionedEntry(in text: String, modelContext: ModelContext, now: Date = Date()) -> Entry? {
        let t = text.lowercased()
        guard !t.hasSuffix("?"), !newEntryStarts.contains(where: { t.hasPrefix($0) }) else { return nil }
        guard changeWords.contains(where: { t.contains($0) }) || t.firstMatch(of: /\bsag\b.*\bab\b/) != nil else { return nil }

        var best: (score: Int, entry: Entry)?
        func consider(_ title: String, _ entry: @autoclosure () -> Entry) {
            let score = match(title: title, in: t)
            if score > 0, score > best?.score ?? 0 { best = (score, entry()) }
        }
        // Events first and soonest first: at equal score the next one is meant.
        let events = ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>(sortBy: [SortDescriptor(\.startTime)]))) ?? [])
            .filter { $0.isAnnual || $0.endTime > now }
        for event in events { consider(event.title, entry(event)) }
        for task in ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []) where task.status == .open { consider(task.title, entry(task)) }
        for routine in ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []) where routine.isActive { consider(routine.title, entry(routine)) }
        return best?.entry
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
        guard subject.kind == .routine, change.action != .delete, change.action != .rename, change.action != .other,
              change.action != .move || change.day != nil || change.shiftMinutes != nil,
              let routine = ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []).first(where: { $0.id == subject.id }) else { return nil }
        let cal = Calendar.current
        guard !routine.occurrences.contains(where: { $0.status == .scheduled && cal.isDate($0.scheduledDate, inSameDayAs: now) }) else { return nil }
        let next = routine.occurrences.filter { $0.status == .scheduled && $0.scheduledDate > now }.min { $0.scheduledDate < $1.scheduledDate }
        let when = next.map { occ in
            " Als Nächstes steht es am \(day(occ.scheduledDate))\(NotificationPlanner.hasTime(occ) ? " um \(clock(occ.scheduledDate)) Uhr" : "") an."
        } ?? ""
        return "„\(routine.title)“ steht heute nicht mehr offen im Plan, da gibt es nichts zu verschieben.\(when)"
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
            let end = start.addingTimeInterval(TimeInterval((c.durationMinutes ?? length) * 60))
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
        let today = routine.occurrences.first { $0.status == .scheduled && cal.isDate($0.scheduledDate, inSameDayAs: now) }
        let id = routine.id.uuidString
        switch c.action {
        case .delete:
            return make("Routine „\(routine.title)“ mit ihrem Verlauf löschen?", ["type": "deleteRoutine", "routineID": id])
        case .complete:
            return today.flatMap { make("„\(routine.title)“ für heute als erledigt markieren?", ["type": "completeOccurrence", "occurrenceID": $0.id.uuidString]) }
        case .skip:
            return today.flatMap { make("„\(routine.title)“ heute auslassen?", ["type": "skipOccurrence", "occurrenceID": $0.id.uuidString]) }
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
            if c.day != nil || c.shiftMinutes != nil {
                // A day or „eine Stunde später" is about today's entry, not about the routine.
                guard let today, NotificationPlanner.hasTime(today) || c.hour != nil, let start = moved(today.scheduledDate, by: c) else { return nil }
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

    private static func day(_ date: Date) -> String { date.formatted(style.weekday(.wide).day().month(.wide)) }
    private static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    private static let style = Date.FormatStyle(locale: Locale(identifier: "de_DE"))
}
