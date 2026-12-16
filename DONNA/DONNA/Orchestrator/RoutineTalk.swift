import Foundation
import SwiftData

/// Changing how often or when an existing routine happens by writing about it:
/// „Mach mal Sport jeden 2. Tag und variabel". Feedback from the alpha: this used to
/// create a second routine next to the first.
@MainActor
enum RoutineTalk {

    static func change(in text: String, modelContext: ModelContext) -> (text: String, json: String)? {
        let t = text.lowercased()
        guard !t.hasSuffix("?"),
              t.firstMatch(of: /\b(heute|morgen|übermorgen)\b/) == nil,
              t.firstMatch(of: /\b(neue?n?|zusätzlich|zusätzliche|noch eine|weitere)\b/) == nil,
              t.firstMatch(of: /\b(nicht|keine?n?|lösch\w*)\b/) == nil,
              t.firstMatch(of: /\d\s*(uhr)?\s*(-|–|bis)\s*\d/) == nil,
              let routine = mentioned(in: text, modelContext: modelContext) else { return nil }
        var wish = RoutineWish()
        RoutineSetup.read(EntryTalk.withoutTitle(text, routine.title), into: &wish)
        let hasRhythm = wish.weekdays != nil || wish.timesPerWeek != nil || wish.intervalDays != nil
        let isLasting = t.firstMatch(of: /\b(immer|künftig|in zukunft|ab jetzt|ab sofort|generell)\b/) != nil
        guard hasRhythm || wish.isFlexible == true || (isLasting && (wish.hour != nil || wish.dayPart != nil)) else { return nil }
        return proposal(wish, for: routine, modelContext: modelContext)
    }

    private static func mentioned(in text: String, modelContext: ModelContext) -> Routine? {
        let t = text.lowercased()
        return ((try? modelContext.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.createdAt)]))) ?? [])
            .filter(\.isActive)
            .map { (routine: $0, score: EntryTalk.match(title: $0.title, in: t)) }
            .filter { $0.score > 0 }
            .max { $0.score < $1.score }?.routine
    }

    /// What the wish leaves open stays as it is.
    static func proposal(_ wish: RoutineWish, for routine: Routine, modelContext: ModelContext) -> (text: String, json: String)? {
        var json: [String: Any] = ["type": "updateRoutine", "routineID": routine.id.uuidString, "routineTitle": routine.title,
                                   "durationMinutes": wish.minutes ?? routine.durationMinutes]
        // Rhythm
        if let interval = wish.intervalDays {
            json["frequency"] = "custom"
            json["intervalDays"] = interval
        } else if let days = wish.weekdays ?? wish.timesPerWeek.map({ RoutineSetup.suggestedDays($0, modelContext: modelContext, ignoring: routine.id) }) {
            json["frequency"] = days.count == 7 ? "daily" : "custom"
            if days.count < 7 { json["weekdays"] = days.map { ($0 + 5) % 7 + 1 }.sorted() }
        } else {
            json["frequency"] = routine.frequency.rawValue
            if routine.intervalDays > 1 { json["intervalDays"] = routine.intervalDays }
            else if routine.frequency == .custom { json["weekdays"] = routine.weekdays.map { ($0 + 5) % 7 + 1 }.sorted() }
        }
        // Time
        let cal = Calendar.current
        if let hour = wish.hour {
            json["preferredTimeHour"] = hour
            json["preferredTimeMinute"] = wish.minute ?? 0
        } else if wish.isFlexible == true || wish.dayPart != nil || routine.isFlexible {
            json["isFlexible"] = true
            if let part = wish.dayPart ?? (wish.isFlexible == true ? nil : routine.dayPart) { json["dayPart"] = part.rawValue }
        } else if let time = routine.preferredTimeOfDay {
            json["preferredTimeHour"] = cal.component(.hour, from: time)
            json["preferredTimeMinute"] = cal.component(.minute, from: time)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]) else { return nil }
        let string = String(decoding: data, as: UTF8.self)
        guard let summary = ProposalDraft(json: string)?.summary else { return nil }
        return ("\(summary) Bisher: \(label(routine)).", string)
    }

    /// „täglich um 07:00", „Mo, Do, Uhrzeit am Vortag"
    static func label(_ routine: Routine) -> String {
        let rhythm = routine.frequencyLabel == "Täglich" ? "täglich" : routine.frequencyLabel.replacingOccurrences(of: "Jeden", with: "jeden")
        if routine.isFlexible { return rhythm + ", Uhrzeit am Vortag" }
        return rhythm + (routine.timeLabel.map { " um \($0)" } ?? "")
    }
}

/// Which routine an activity belongs to: „Gym" and „Fußball" are today's „Sport".
@MainActor
enum Activities {
    static let separatePrefix = "separate_"

    private static let generic: Set<String> = ["sport", "training", "bewegung", "workout", "fitness", "lernen", "lernzeit", "lernblock", "studium", "unikram"]

    /// A general routine („Sport") covers everything of its kind; a specific one („Yoga") only itself.
    static func covers(_ routine: Routine, title: String, category: RoutineCategory) -> Bool {
        let own = routine.title.lowercased(), other = title.lowercased()
        if own == other { return true }
        let words = own.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        let isGeneric = words.contains { generic.contains($0) }
        let kind = routine.category == .custom ? DayAdvisor.category(of: routine.title) : routine.category
        if isGeneric, kind != .custom, kind == category { return true }
        // At the beginning of a word: „Transport" is no „Sport".
        return own.count >= 4 && (" " + other).contains(" " + own)
    }

    /// The open entry of that day which the activity would fulfil.
    static func occurrence(title: String, category: RoutineCategory, on day: Date, modelContext: ModelContext) -> RoutineOccurrence? {
        let key = separatePrefix + title.lowercased()
        guard !((try? modelContext.fetch(FetchDescriptor<Preference>())) ?? []).contains(where: { $0.key == key }) else { return nil }
        return ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>(sortBy: [SortDescriptor(\.scheduledDate)]))) ?? []).first { occ in
            guard occ.status == .scheduled, occ.titleOverride == nil, let routine = occ.routine, routine.isActive else { return false }
            return Calendar.current.isDate(occ.scheduledDate, inSameDayAs: day) && covers(routine, title: title, category: category)
        }
    }

    static func json(occurrence: RoutineOccurrence, title: String, start: Date, minutes: Int, eventID: UUID? = nil) -> [String: Any] {
        var json: [String: Any] = ["type": "countAsRoutine", "occurrenceID": occurrence.id.uuidString, "title": title,
                                   "start": start.timeIntervalSince1970, "durationMinutes": minutes]
        if let eventID { json["eventID"] = eventID.uuidString }
        return json
    }

    /// Appointments of today and tomorrow that are probably the routine itself.
    static func hint(modelContext: ModelContext, now: Date = Date()) -> Hint? {
        let cal = Calendar.current
        guard let limit = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now)) else { return nil }
        let events = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events)
            .filter { $0.startTime > now && $0.startTime < limit && !$0.isAnnual && !$0.spansWholeDay }
            .sorted { $0.startTime < $1.startTime }
        for event in events {
            guard let occ = occurrence(title: event.title, category: DayAdvisor.category(of: event), on: event.startTime, modelContext: modelContext),
                  let routine = occ.routine else { continue }
            let day = cal.isDate(event.startTime, inSameDayAs: now) ? "heute" : "morgen"
            let minutes = Int(event.endTime.timeIntervalSince(event.startTime) / 60)
            return Hint(key: "same_\(event.id.uuidString)", kind: .routine,
                        text: "\(day.capitalized) stehen „\(event.title)“ und deine Routine „\(routine.title)“ im Plan. Ist das dasselbe?",
                        actions: [
                            .command("Ja, zählt als „\(routine.title)“", json(occurrence: occ, title: event.title, start: event.startTime, minutes: minutes, eventID: event.isExternal ? nil : event.id),
                                     done: "„\(event.title)“ ist \(day) dein „\(routine.title)“."),
                            .command("Nein, zusätzlich", ["type": "keepSeparate", "title": event.title],
                                     done: "Alles klar, „\(event.title)“ bleibt ein eigener Termin. Danach frage ich nicht mehr."),
                        ])
        }
        return nil
    }

    /// The same routine twice.
    static func duplicateHint(modelContext: ModelContext) -> Hint? {
        let routines = ((try? modelContext.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []).filter(\.isActive)
        for (index, first) in routines.enumerated() {
            guard let second = routines.dropFirst(index + 1).first(where: { $0.title.lowercased() == first.title.lowercased() }) else { continue }
            let a = RoutineTalk.label(first), b = RoutineTalk.label(second)
            return Hint(key: "twice_\(first.id.uuidString)_\(second.id.uuidString)", kind: .routine,
                        text: "„\(first.title)“ gibt es zweimal: \(a) und \(b). Welche soll bleiben?",
                        actions: [
                            .command("Nur die neue", ["type": "deleteRoutine", "routineID": first.id.uuidString], done: "Es bleibt „\(first.title)“, \(b)."),
                            .command("Nur die alte", ["type": "deleteRoutine", "routineID": second.id.uuidString], done: "Es bleibt „\(first.title)“, \(a)."),
                            HintAction(label: "Beide behalten", effect: .close),
                        ])
        }
        return nil
    }
}

/// „morgen Uni" says where, not what. Asked before anything is planned, if it matters.
@MainActor
enum Ambiguity {
    private static let places: Set<String> = ["uni", "universität", "hochschule", "campus", "fh", "bib", "bibliothek", "stabi", "unibib"]
    private static let filler: Set<String> = Set("""
    heute morgen übermorgen montag dienstag mittwoch donnerstag freitag samstag sonntag früh vormittag vormittags mittag mittags nachmittag nachmittags abend abends \
    bin ich gehe geh geht in der die zur zum an um uhr von bis ab muss will möchte hin dann wieder auch am im den ist den ganzen tag trag ein termin bitte
    """.split { $0.isWhitespace }.map(String.init))

    static let options = ["Lernen", "Veranstaltung"]

    /// An appointment with a clock time although nobody said anything that could be one.
    static func isTimeInvented(_ proposal: [String: Any], said: [String]) -> Bool {
        guard proposal["type"] as? String == "createEvent", proposal["isAllDay"] as? Bool != true, proposal["isAnnual"] as? Bool != true else { return false }
        let hint = /\d|uhr|halb|viertel|mittag|morgens|früh|abend|nacht|ganz|jetzt|gleich|stunde|minute|\b(ein|eins|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn|elf|zwölf)\b/
        return !said.contains { $0.lowercased().firstMatch(of: hint) != nil }
    }

    static func question(in text: String, modelContext: ModelContext) -> String? {
        let words = text.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        let rest = words.filter { !filler.contains($0) }
        guard rest.count == 1, let place = rest.first, places.contains(place), !text.hasSuffix("?") else { return nil }
        let learns = ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []).contains {
            $0.isActive && ($0.category == .learning || DayAdvisor.category(of: $0.title) == .learning)
        }
        return learns ? "Lernst du dort, oder hast du eine Veranstaltung?" : nil
    }
}
