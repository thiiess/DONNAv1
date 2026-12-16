import Foundation
import SwiftData

/// Looking ahead (V2-S3 „Prüfung am 15. Mai", V2-S5 learning times): what DONNA can offer
/// before something important, or when a habit has already formed. Everything on the device.
@MainActor
enum Preparation {
    struct Slot: Equatable { let start: Date; let end: Date }

    private static let exams = ["klausur", "prüfung", "examen", "abschlussprüfung", "nachklausur"]
    private static let occasions = ["vorstellungsgespräch", "bewerbungsgespräch", "präsentation", "referat", "vortrag", "verteidigung"]

    /// By word endings („Matheklausur"): „Klausurvorbereitung" is the learning, not the exam.
    private static func matches(_ title: String, _ words: [String]) -> Bool {
        guard DayAdvisor.category(of: title) != .learning else { return false }
        let t = title.lowercased()
        guard !t.contains("tüv"), !t.contains("fahrzeug") else { return false }
        return t.components(separatedBy: CharacterSet.letters.inverted).contains { word in
            words.contains { word.hasSuffix($0) || word.hasSuffix($0 + "en") }
        }
    }

    /// The next exam or occasion that nothing has been planned for.
    static func hint(modelContext: ModelContext, extra: [CalendarEvent] = [], now: Date = Date()) -> Hint? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let events = ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + extra
        let tasks = (try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []
        func daysUntil(_ date: Date) -> Int { cal.dateComponents([.day], from: today, to: cal.startOfDay(for: date)).day ?? 0 }

        for event in events.sorted(by: { $0.startTime < $1.startTime }) where !event.isAnnual {
            let days = daysUntil(event.startTime)
            if matches(event.title, exams), (3...21).contains(days) {
                let planned = events.filter { DayAdvisor.category(of: $0.title) == .learning && $0.startTime > now && $0.startTime < event.startTime }
                guard planned.count < 2 else { continue }
                let slots = freeSlots(before: event.startTime, events: events, modelContext: modelContext, now: now)
                guard slots.count >= 2 else { continue }
                let list = slots.map { "\(day($0.start)) um \(clock($0.start))" }.joined(separator: ", ")
                return Hint(key: "prepare_\(event.id.uuidString)", kind: .preparation,
                            text: "„\(event.title)“ ist in \(days) Tagen. Soll ich davor Zeit zum Lernen freihalten, je 90 Minuten? Frei wäre: \(list).",
                            actions: [.command("\(slots.count) Termine eintragen", [
                                "type": "createEvents", "title": "Lernen: \(event.title)",
                                "events": slots.map { ["start": $0.start.timeIntervalSince1970, "end": $0.end.timeIntervalSince1970] },
                            ]), .reject("Nicht nötig")], day: event.startTime, entries: [event.id])
            }
            if matches(event.title, occasions), (2...10).contains(days),
               !tasks.contains(where: { $0.title.lowercased().contains(event.title.lowercased()) }),
               let due = cal.date(byAdding: .day, value: -1, to: event.startTime) {
                return Hint(key: "prepare_\(event.id.uuidString)", kind: .preparation,
                            text: "„\(event.title)“ ist in \(days) Tagen. Soll ich eine Aufgabe zur Vorbereitung anlegen, fällig am \(day(due))?",
                            actions: [.command("Aufgabe anlegen", [
                                "type": "createTask", "title": "\(event.title) vorbereiten", "dueDate": DateFormatter.isoDate.string(from: due), "priority": "none",
                            ]), .reject("Nicht nötig")], day: event.startTime, entries: [event.id])
            }
        }
        return nil
    }

    /// Up to four free stretches of 90 minutes, spread over the days before `deadline`.
    static func freeSlots(before deadline: Date, events: [CalendarEvent], modelContext: ModelContext, now: Date) -> [Slot] {
        let cal = Calendar.current
        let focus = FocusTime.startHour(modelContext: modelContext, now: now)
        let hours = ([focus, focus + 2, focus - 2, 10, 14, 16, 18]).filter { (8...20).contains($0) }
        let occurrences = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { $0.status == .scheduled && $0.routine?.isActive == true && NotificationPlanner.hasTime($0) }
        let sleep = (try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []
        let detector = ConflictDetector()

        func slot(on day: Date) -> Slot? {
            // Holidays stay holidays.
            guard !events.contains(where: { $0.isMultiDay && $0.occurs(on: day) }) else { return nil }
            for hour in hours {
                guard let start = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) else { continue }
                let end = start.addingTimeInterval(90 * 60)
                let isBusy = detector.checkTimedEvent(start: start, end: end, against: events, sleepWindows: sleep).hasConflicts
                    || occurrences.contains { $0.scheduledDate < end && start < $0.scheduledDate.addingTimeInterval(TimeInterval(($0.minutes) * 60)) }
                if !isBusy { return Slot(start: start, end: end) }
            }
            return nil
        }
        let today = cal.startOfDay(for: now)
        let days = cal.dateComponents([.day], from: today, to: cal.startOfDay(for: deadline)).day ?? 0
        guard days > 1 else { return [] }
        let free = (1..<days).compactMap { cal.date(byAdding: .day, value: $0, to: today) }.compactMap(slot)
        let wanted = min(4, max(2, days / 3), free.count)
        guard wanted > 0 else { return [] }
        // Evenly spread, the last one close to the day itself.
        return (1...wanted).map { free[$0 * free.count / wanted - 1] }
    }

    /// Four learning blocks at about the same time within four weeks → offer a routine (V2-S5).
    static func learningHabit(modelContext: ModelContext, now: Date = Date()) -> Hint? {
        let cal = Calendar.current
        let from = now.addingTimeInterval(-28 * 86_400)
        let routines = ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []).filter(\.isActive)
        guard !routines.contains(where: { $0.category == .learning || DayAdvisor.category(of: $0.title) == .learning }) else { return nil }
        let blocks = ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []).filter {
            $0.seriesID == nil && !$0.isAnnual && !$0.spansWholeDay && $0.startTime > from && $0.startTime < now && DayAdvisor.category(of: $0.title) == .learning
        }
        for first in 6...21 {
            let near = blocks.filter { (first...(first + 1)).contains(cal.component(.hour, from: $0.startTime)) }
            let days = Set(near.map { cal.startOfDay(for: $0.startTime) })
            guard days.count >= 4 else { continue }
            let later = near.filter { cal.component(.hour, from: $0.startTime) > first }.count
            let hour = later * 2 > near.count ? first + 1 : first
            let lengths = near.map { Int($0.endTime.timeIntervalSince($0.startTime) / 60) }.sorted()
            let minutes = min(90, max(15, lengths[lengths.count / 2]))
            let weekdays = Set(days.map { cal.component(.weekday, from: $0) })
            let names = weekdays.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }.map { ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"][$0 - 1] }
            let isDaily = weekdays.count >= 6
            return Hint(key: "habit_learning_\(hour)", kind: .series,
                        text: "Du hast in den letzten Wochen \(days.count)-mal gegen \(hour) Uhr gelernt. Soll daraus eine Routine werden, \(isDaily ? "täglich" : names.joined(separator: ", ")) um \(hour):00 für \(minutes) Minuten?",
                        actions: [.command("Routine anlegen", [
                            "type": "createRoutine", "title": "Lernen", "frequency": isDaily ? "daily" : "custom", "category": "learning",
                            "preferredTimeHour": hour, "preferredTimeMinute": 0, "durationMinutes": minutes,
                            "weekdays": weekdays.map { ($0 + 5) % 7 + 1 }.sorted(),   // 1 = Monday, as in buildCommand
                        ]), .reject("Nein")])
        }
        return nil
    }

    /// After a recovery day was set (V2-S3): offer tomorrow for what would otherwise be gone.
    static func recoveryQuestion(modelContext: ModelContext, now: Date = Date()) -> Hint? {
        let cal = Calendar.current
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: now) else { return nil }
        let all = (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []
        let dropped = all.filter { occ in
            occ.status == .skipped && occ.skippedReason == CommandHandler.recoverySkipReason && cal.isDate(occ.scheduledDate, inSameDayAs: now)
                && !all.contains { $0.routine?.id == occ.routine?.id && cal.isDate($0.scheduledDate, inSameDayAs: tomorrow) }
        }
        let names = dropped.map(\.title)
        guard !names.isEmpty else { return nil }
        return Hint(key: "", kind: .recovery,
                    text: "\(names.prefix(3).map { "„\($0)“" }.joined(separator: " und ")) \(names.count == 1 ? "entfällt" : "entfallen") heute. Soll ich \(names.count == 1 ? "es" : "sie") auf morgen legen?",
                    actions: [.command("Auf morgen legen", ["type": "moveToTomorrow", "occurrenceIDs": dropped.map(\.id.uuidString)]),
                              HintAction(label: "Entfallen lassen", effect: .close)])
    }

    private static func day(_ date: Date) -> String { date.formatted(Date.FormatStyle(locale: Locale(identifier: "de_DE")).weekday(.abbreviated).day().month(.defaultDigits)) }
    private static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

/// Sports the user added (V2-S5): DONNA's own word list cannot know „Padel" or „Aqua Zumba".
struct CustomSport: Codable, Equatable, Identifiable {
    enum Load: String, Codable, CaseIterable {
        case legs, upper, fullBody, light
        var label: String {
            switch self {
            case .legs: "Beine"
            case .upper: "Oberkörper"
            case .fullBody: "Ganzer Körper"
            case .light: "Locker"
            }
        }
    }
    var name: String
    var load: Load
    var id: String { name.lowercased() }

    static let key = "donna_sport_types"
    static func all(_ defaults: UserDefaults = .standard) -> [CustomSport] {
        defaults.string(forKey: key).flatMap { try? JSONDecoder().decode([CustomSport].self, from: Data($0.utf8)) } ?? []
    }
    static func save(_ types: [CustomSport], _ defaults: UserDefaults = .standard) {
        defaults.set((try? JSONEncoder().encode(types)).map { String(decoding: $0, as: UTF8.self) }, forKey: key)
    }
    static func matching(_ title: String) -> CustomSport? {
        let t = title.lowercased()
        return all().first { !$0.id.isEmpty && t.contains($0.id) }
    }
}
