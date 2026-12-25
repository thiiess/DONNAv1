import XCTest
import SwiftData
@testable import DONNA

@MainActor
final class NotificationPlannerTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!
    /// Fixed clock: Monday 11.01.2027, 06:00.
    private let now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 11, hour: 6))!

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 11 + day, hour: hour, minute: minute))!
    }

    @discardableResult
    private func addRoutine(_ title: String, at scheduled: Date, hasTime: Bool = true) -> RoutineOccurrence {
        let routine = Routine(title: title, frequency: .daily, preferredTimeOfDay: hasTime ? scheduled : nil, durationMinutes: 30)
        let occ = RoutineOccurrence(routine: routine, scheduledDate: scheduled)
        context.insert(routine)
        context.insert(occ)
        return occ
    }

    private func plan(_ settings: NotificationSettings) -> [PlannedNotification] {
        NotificationPlanner.plan(modelContext: context, settings: settings, now: now)
    }

    func testNothingExtraWithoutOptIn() {
        addRoutine("Sport", at: date(0, 10))
        XCTAssertEqual(plan(.init()).map(\.id).filter { !$0.hasPrefix("routine_reminder_") }, [])
    }

    func testFollowUpComesAfterPlannedEndAndAsksOpenly() throws {
        let occ = addRoutine("Sport", at: date(0, 10))
        let item = try XCTUnwrap(plan(.init(followUps: true)).first { $0.id.hasPrefix("routine_followup_") })
        XCTAssertEqual(item.date, date(0, 10, 40))
        XCTAssertEqual(item.occurrenceID, occ.id)
        XCTAssertEqual(item.title, "Sport")
    }

    func testFollowUpsForEveryRoutineButQuietAtNight() {
        for hour in [9, 12, 15, 22] { addRoutine("R\(hour)", at: date(0, hour)) }
        addRoutine("Spät", at: date(1, 21, 45))
        // Run 3: at most one follow-up a day, the first; none in the night.
        let titles = plan(.init(followUps: true)).filter { $0.id.hasPrefix("routine_followup_") }.map(\.title)
        XCTAssertEqual(titles, ["R9"])
    }

    func testRoutineWithoutTimeGetsNoMidnightReminder() {
        addRoutine("Lesen", at: date(1, 0), hasTime: false)
        XCTAssertTrue(plan(.init(followUps: true)).isEmpty)
    }

    func testMorningAndEveningUseRealFacts() throws {
        context.insert(CalendarEvent(title: "Zahnarzt", startTime: date(0, 9), endTime: date(0, 10)))
        context.insert(CalendarEvent(title: "Kino", startTime: date(0, 20), endTime: date(0, 22)))
        context.insert(CalendarEvent(title: "Seminar", startTime: date(1, 14), endTime: date(1, 16)))
        let items = plan(.init(morning: DateComponents(hour: 7, minute: 30), evening: DateComponents(hour: 20, minute: 30)))
        let morning = try XCTUnwrap(items.first { $0.date == date(0, 7, 30) })
        let evening = try XCTUnwrap(items.first { $0.date == date(0, 20, 30) })
        XCTAssertTrue(morning.body.hasPrefix("Heute: Zahnarzt um 09:00 und Kino um 20:00."), morning.body)
        XCTAssertTrue(evening.body.hasSuffix("Morgen: Seminar um 14:00."), evening.body)
    }

    /// Sport and learning like appointments, supplements only in the morning, care not at all.
    func testOverviewNamesWhatTakesUpTheDay() throws {
        func add(_ title: String, _ category: RoutineCategory, _ day: Int, _ hour: Int?, minutes: Int = 60, kind: RoutineKind = .build) {
            let routine = Routine(title: title, frequency: .daily, preferredTimeOfDay: hour.map { date(0, $0) }, durationMinutes: minutes, category: category)
            routine.kindRaw = kind.rawValue
            context.insert(routine)
            context.insert(RoutineOccurrence(routine: routine, scheduledDate: date(day, hour ?? 0)))
        }
        for day in 0...1 {
            add("Lernen", .learning, day, 15); add("Sport", .sport, day, nil); add("Pflege", .skincare, day, 8); add("Frühstück", .nutrition, day, 8)
            add("Supplements", .nutrition, day, 9, minutes: 5, kind: .must); add("Notizen", .custom, day, 12, minutes: 10)
        }
        let items = plan(.init(morning: DateComponents(hour: 7, minute: 30), evening: DateComponents(hour: 20, minute: 30)))
        let morning = try XCTUnwrap(items.first { $0.date == date(0, 7, 30) }).body, evening = try XCTUnwrap(items.first { $0.date == date(0, 20, 30) }).body
        XCTAssertTrue(morning.hasPrefix("Heute: Lernen um 15:00 und Sport ohne feste Uhrzeit. Dazu: Supplements um 09:00."), morning)
        XCTAssertTrue(evening.hasSuffix("Morgen: Lernen um 15:00 und Sport ohne feste Uhrzeit."), evening)
        let briefing = ProactiveMonitor().buildMorningBriefingText(modelContext: context, referenceDate: date(0, 7))
        XCTAssertTrue(briefing.hasPrefix("Guten Morgen. Heute: Lernen um 15:00 und Sport ohne feste Uhrzeit. Dazu: Supplements um 09:00."), briefing)
        XCTAssertFalse(briefing.contains("Pflege"), briefing)
    }

    func testWordingDoesNotRepeatWithinTheWeekAndIsStable() {
        // The evening is planned two days ahead; opened every day, a week brings seven different lines.
        let settings = NotificationSettings(evening: DateComponents(hour: 20, minute: 30))
        XCTAssertEqual(plan(settings).count, 2)
        let bodies = (0..<7).compactMap { day in
            NotificationPlanner.plan(modelContext: context, settings: settings, now: date(day, 6)).first?.body
        }
        XCTAssertEqual(bodies.count, 7)
        XCTAssertEqual(Set(bodies).count, 7)
        XCTAssertEqual(plan(settings).map(\.body), plan(settings).map(\.body))
    }

    func testStaysBelowSystemLimit() {
        for i in 0..<80 {
            let start = date(1 + i % 5, 8 + i % 12, i % 60)
            context.insert(CalendarEvent(title: "T\(i)", startTime: start, endTime: start.addingTimeInterval(900)))
        }
        let time = DateComponents(hour: 7, minute: 30)
        XCTAssertLessThanOrEqual(plan(.init(morning: time, evening: time, followUps: true)).count, NotificationPlanner.maxPending)
    }

    func testWordingKeepsTheTone() {
        for line in NotificationPlanner.morningLines + NotificationPlanner.eveningLines + NotificationPlanner.followUpLines {
            XCTAssertFalse(line.contains("!"), line)
            XCTAssertFalse(line.lowercased().contains("geschafft"), line)
        }
    }

    func testButtonsSettleOnlyOpenOccurrences() {
        let occ = addRoutine("Sport", at: date(0, 10))
        try? context.save()
        NotificationActionHandler.apply(action: NotificationActionHandler.doneAction, occurrenceID: occ.id, modelContext: context)
        XCTAssertEqual(occ.status, .completed)
        NotificationActionHandler.apply(action: NotificationActionHandler.skipAction, occurrenceID: occ.id, modelContext: context)
        XCTAssertEqual(occ.status, .completed, "a late tap must not overwrite the first answer")
    }
}
