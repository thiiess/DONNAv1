import Foundation
import SwiftData

/// The rules about recovery, sleep, breaks and full days. Looks at the plan and says one
/// concrete thing; it never judges what was or was not done (Fundament, V2-S11).
/// Detection lives in ScienceEngine (pure, tested), the wording here.
@MainActor
enum DayAdvisor {

    struct Block {
        let title: String
        let start: Date
        let end: Date
        let category: RoutineCategory
        /// Set when DONNA may offer to move it.
        var occurrenceID: UUID?
        var minutes: Int { Int(end.timeIntervalSince(start) / 60) }
    }

    /// Most important first. `extra` are events from other calendars.
    static func hints(modelContext: ModelContext, extra: [CalendarEvent] = [], now: Date = Date()) -> [Hint] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        // In the evening the next day is the one that can still be changed.
        let offset = cal.component(.hour, from: now) >= 17 ? 1 : 0
        guard let day = cal.date(byAdding: .day, value: offset, to: today) else { return [] }
        let word = offset == 0 ? "Heute" : "Morgen"
        let week = ISO8601DateFormatter.string(from: weekStart(now), timeZone: .current, formatOptions: [.withFullDate])

        let events = ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + extra
        let occurrences = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { $0.routine?.isActive == true && NotificationPlanner.hasTime($0) && $0.status != .skipped }
        func blocks(_ offset: Int) -> [Block] {
            guard let d = cal.date(byAdding: .day, value: offset, to: day) else { return [] }
            return Self.blocks(on: d, events: events, occurrences: occurrences)
        }
        let plan = blocks(0)
        var result: [Hint] = []

        // Full day
        let engine = ScienceEngine()
        // Fixed work (the same time on three or more days a week) is the frame of the day, not its load (run 3, R3-11).
        let work = Set(events.filter { $0.occurs(on: day) && NotificationPlanner.isEveryday($0, among: events) }.map { "\($0.title)|\($0.startTime.timeIntervalSince1970)" })
        let load = plan.filter { !work.contains("\($0.title)|\($0.start.timeIntervalSince1970)") }
            .map { ActivityBlockSnapshot(startTime: $0.start, endTime: $0.end, category: $0.category) }
        if engine.checkDailyOverload(activities: load) != nil {
            let hours = load.reduce(0) { $0 + $1.durationMinutes } / 60
            result.append(Hint(key: "load_\(DateFormatter.isoDate.string(from: day))", kind: .load,
                               text: "\(word) sind rund \(hours) Stunden verplant. Soll etwas davon auf einen anderen Tag?",
                               actions: [HintAction(label: "Tag ansehen", effect: .open, value: AppTab.calendar.rawValue), .reject("So lassen")], day: day))
        }

        // Recovery after sport
        let sport = plan.filter { isStraining($0) }.map(session)
        let before = (blocks(-1) + blocks(-2)).filter { isStraining($0) }.map(session)
        for planned in sport {
            // The same title every day is a habit the user chose, not an oversight.
            let others = before.filter { $0.title.lowercased() != planned.title.lowercased() }
            let yesterday = others.filter { planned.date.timeIntervalSince($0.date) < 30 * 3600 }
            guard engine.checkSameMuscleGroup(plannedSession: planned, recentSessions: others) != nil
                    || engine.checkLegTrainingAfterRunning(plannedSession: planned, yesterdaySessions: yesterday) != nil,
                  let earlier = others.max(by: { $0.date < $1.date }),
                  let block = plan.first(where: { $0.title == planned.title }) else { continue }
            var actions: [HintAction] = []
            if let id = block.occurrenceID, let later = cal.date(byAdding: .day, value: 1, to: block.start) {
                actions.append(.command("Einen Tag später", moveOccurrence(id, to: later)))
            }
            result.append(Hint(key: "sport_\(earlier.title.lowercased())_\(planned.title.lowercased())", kind: .sport,
                               text: "„\(planned.title)“ liegt kurz nach „\(earlier.title)“ und beansprucht ähnliche Muskeln. Die erholen sich in etwa zwei Tagen.",
                               actions: actions + [.reject("So lassen")], day: block.start, entries: [block.occurrenceID].compactMap { $0 }))
            break
        }
        let sportWeek = (0..<7).flatMap { blocks($0) }.filter { isStraining($0) }
        if Set(sportWeek.map { $0.title.lowercased() }).count > 1,
           engine.checkWeeklySessionCount(sessionsLastSevenDays: sportWeek.map(session)) != nil {
            result.append(Hint(key: "sport_rest_\(week)", kind: .sport,
                               text: "In den nächsten sieben Tagen ist jeden Tag Sport geplant. Ein freier Tag dazwischen hilft bei der Erholung.",
                               actions: everyOtherDay(modelContext) + [HintAction(label: "Woche ansehen", effect: .open, value: AppTab.calendar.rawValue), .reject("So lassen")]))
        }

        // Breaks while learning, and distance to the sleep hours
        let window = ((try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []).max { $0.date < $1.date }
        for block in plan where block.category == .learning {
            let snapshot = LearningSessionSnapshot(id: UUID(), title: block.title, date: block.start, startTime: block.start,
                                                   endTime: block.end, durationMinutes: block.minutes)
            // Long blocks need no message: the breaks are drawn into the block itself (LearnBands).
            if let window, engine.checkLearningBeforeSleep(session: snapshot, sleepWindow: snapshotOf(window)) != nil {
                var actions: [HintAction] = []
                if let id = block.occurrenceID, let earlier = cal.date(byAdding: .hour, value: -1, to: block.start), earlier > now {
                    actions.append(.command("Eine Stunde früher", moveOccurrence(id, to: earlier)))
                }
                result.append(Hint(key: "learning_late_\(block.title.lowercased())", kind: .learning,
                                   text: "„\(block.title)“ endet kurz vor deiner Schlafzeit. Mit etwas Abstand schläft es sich leichter ein.",
                                   actions: actions + [.reject("So lassen")], day: block.start, entries: [block.occurrenceID].compactMap { $0 }))
                break
            }
        }

        // Short nights, as planned — DONNA does not measure sleep.
        if let window, engine.checkShortSleep(sleepWindow: snapshotOf(window)) != nil {
            let hours = String(format: "%.1f", Double(window.durationMinutes) / 60).replacingOccurrences(of: ".", with: ",")
            result.append(Hint(key: "sleep_short_\(week)", kind: .sleep,
                               text: "Deine Schlafzeit ist mit \(hours) Stunden eingetragen. Die meisten Erwachsenen brauchen sieben oder mehr.",
                               actions: [HintAction(label: "Schlafzeit ansehen", effect: .open, value: AppTab.settings.rawValue), .reject("So lassen")]))
        }

        // Evenings (V2-S8): more than three of the week taken by events, some still ahead
        let start = weekStart(now)
        let evenings = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }.filter { hasEvening($0, events: events) }
        if evenings.count > 3, evenings.contains(where: { $0 >= today }) {
            result.append(Hint(key: "evenings_\(week)", kind: .load,
                               text: "Diese Woche sind \(evenings.count) Abende verplant. Soll einer davon frei bleiben?",
                               actions: [HintAction(label: "Woche ansehen", effect: .open, value: AppTab.calendar.rawValue), .reject("So lassen")],
                               day: evenings.first { $0 >= today }))
        }
        return result
    }

    /// The daily sport routine, if there is one, every other day instead.
    private static func everyOtherDay(_ modelContext: ModelContext) -> [HintAction] {
        guard let daily = ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []).first(where: { $0.isActive && $0.frequency == .daily && $0.category == .sport }) else { return [] }
        var wish = RoutineWish()
        wish.intervalDays = 2
        guard let change = RoutineTalk.proposal(wish, for: daily, modelContext: modelContext),
              let json = try? JSONSerialization.jsonObject(with: Data(change.json.utf8)) as? [String: Any] else { return [] }
        return [.command("„\(daily.title)“ jeden 2. Tag", json, done: "„\(daily.title)“ steht jetzt jeden zweiten Tag im Plan.")]
    }

    // MARK: - Reading the plan

    static func blocks(on day: Date, events: [CalendarEvent], occurrences: [RoutineOccurrence]) -> [Block] {
        let cal = Calendar.current
        let fromEvents = events.filter { $0.occurs(on: day) && !$0.isAnnual && !$0.spansWholeDay }
            .map { Block(title: $0.title, start: $0.startTime, end: $0.endTime, category: category(of: $0)) }
        let fromRoutines = occurrences.filter { cal.isDate($0.scheduledDate, inSameDayAs: day) }.compactMap { occ -> Block? in
            guard let routine = occ.routine else { return nil }
            return Block(title: occ.title, start: occ.scheduledDate,
                         end: occ.scheduledDate.addingTimeInterval(TimeInterval(occ.minutes * 60)),
                         category: routine.category == .custom ? category(of: occ.title) : routine.category,
                         occurrenceID: occ.status == .scheduled ? occ.id : nil)
        }
        return (fromEvents + fromRoutines).sorted { $0.start < $1.start }
    }

    private static let sportWords = ["fußball", "jogg", "laufen", "lauftraining", "lauftreff", "gym", "kraft", "beintraining", "schwimm", "radfahr",
                                     "radtour", "tennis", "handball", "basketball", "volleyball", "kletter", "boulder", "badminton", "fitness", "workout",
                                     "padel", "squash", "hockey", "rugby", "golf", "reiten", "reitstunde", "yoga", "pilates", "crossfit", "zumba", "tanz", "turnen", "judo", "karate",
                                     "boxtraining", "kickbox", "kampfsport", "skifahren", "snowboard", "wandern", "spinning", "cardio", "hiit", "rudern", "ruder", "surfen", "tischtennis",
                                     "football", "fussball", "leichtathletik", "marathon", "sport", "training"]
    /// Moving, but nothing to recover from.
    private static let lightWords = ["yoga", "pilates", "wandern", "golf", "tischtennis", "tanz"]
    private static let learningWords = ["lernen", "lernblock", "lerngruppe", "lernzeit", "klausurvorbereitung", "prüfungsvorbereitung"]

    /// What the chat understood counts where the words alone say nothing.
    static func category(of event: CalendarEvent) -> RoutineCategory {
        let own = category(of: event.title)
        return own == .custom ? event.categoryRaw.flatMap(RoutineCategory.init(rawValue:)) ?? .custom : own
    }

    /// By the beginning of words: „lauf" must not be found in „Auflauf", „leg" not in „Kollege".
    static func category(of title: String) -> RoutineCategory {
        if CustomSport.matching(title) != nil { return .sport }
        let words = title.lowercased().components(separatedBy: CharacterSet.letters.inverted)
        if words.contains(where: { word in sportWords.contains { word.hasPrefix($0) } }) { return .sport }
        if words.contains(where: { word in learningWords.contains { word.hasPrefix($0) } }) { return .learning }
        return .custom
    }

    private static func hasEvening(_ day: Date, events: [CalendarEvent]) -> Bool {
        let cal = Calendar.current
        guard let six = cal.date(bySettingHour: 18, minute: 0, second: 0, of: day), let midnight = cal.date(byAdding: .hour, value: 6, to: six) else { return false }
        return events.contains { event in
            !event.isAnnual && !event.spansWholeDay && event.occurs(on: day)
                && min(event.endTime, midnight).timeIntervalSince(max(event.startTime, six)) >= 3600
        }
    }

    private static func weekStart(_ date: Date) -> Date { Calendar.current.dateInterval(of: .weekOfYear, for: date)?.start ?? date }
    /// „Locker" needs no recovery.
    private static func isStraining(_ b: Block) -> Bool { 
        guard b.category == .sport else { return false }
        if let own = CustomSport.matching(b.title) { return own.load != .light }
        let title = b.title.lowercased()
        return !lightWords.contains { title.contains($0) }
    }
    private static func session(_ b: Block) -> SportSessionSnapshot {
        var session = SportSessionSnapshot(id: UUID(), title: b.title, date: b.start, startTime: b.start, endTime: b.end, durationMinutes: b.minutes)
        switch CustomSport.matching(b.title)?.load {
        case .legs:     session.muscles = .legs
        case .upper:    session.muscles = .upper
        case .fullBody: session.muscles = .fullBody
        default:        break
        }
        return session
    }
    private static func snapshotOf(_ w: SleepWindow) -> ScienceSleepSnapshot {
        ScienceSleepSnapshot(date: w.date, bedtime: w.bedtime, wakeTime: w.wakeTime, isProtected: w.isProtected)
    }
    private static func length(_ minutes: Int) -> String {
        let hours = Double(minutes) / 60
        return hours == hours.rounded() ? "\(Int(hours)) Stunden" : String(format: "%.1f", hours).replacingOccurrences(of: ".", with: ",") + " Stunden"
    }
    static func moveOccurrence(_ id: UUID, to date: Date) -> [String: Any] {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return ["type": "moveOccurrence", "occurrenceID": id.uuidString, "date": DateFormatter.isoDate.string(from: date),
                "startHour": c.hour ?? 0, "startMinute": c.minute ?? 0]
    }
}
