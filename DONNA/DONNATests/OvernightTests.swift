import XCTest
import SwiftData
@testable import DONNA

/// Events past midnight, the sleep hours as a rule the user may break, series made later,
/// and half a year of data.
@MainActor
final class OvernightTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!
    private var handler: CommandHandler { CommandHandler(modelContext: context) }
    private let cal = Calendar.current

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
        AppRouter.shared.subject = nil
    }

    private func at(_ day: Int, _ hour: Int) -> Date {
        cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
    }
    private func events() -> [CalendarEvent] {
        ((try? context.fetch(FetchDescriptor<CalendarEvent>())) ?? []).sorted { $0.startTime < $1.startTime }
    }
    private func protectSleep() { _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7))) }

    func testOvernightEventBelongsToItsFirstDay() {
        _ = handler.execute(.createEvent(title: "Party", start: at(2, 22), end: at(3, 2), locked: false, notes: nil))
        let party = events()[0]
        XCTAssertTrue(party.occurs(on: at(2, 12)))
        XCTAssertFalse(party.occurs(on: at(3, 12)))
        XCTAssertTrue(party.carriesOver(into: at(3, 12)))
        XCTAssertFalse(party.carriesOver(into: at(4, 12)))
        XCTAssertFalse(party.carriesOver(into: at(2, 12)))
    }

    func testChatAsksBeforeUsingTheSleepHours() async {
        protectSleep()
        _ = handler.execute(.createEvent(title: "Party", start: at(2, 20), end: at(2, 22), locked: false, notes: nil))
        let o = InteractionOrchestrator(modelContext: context)
        await o.process(userInput: "Verschieb die Party auf 22 Uhr")
        o.confirm()
        XCTAssertEqual(o.phase, .awaitingConsent)
        XCTAssertTrue(o.currentProposal?.contains("Trotzdem") == true, o.currentProposal ?? "")
        XCTAssertEqual(events()[0].startTime, at(2, 20))
        o.confirm()
        XCTAssertEqual(events()[0].startTime, at(2, 22))
        XCTAssertEqual(events()[0].endTime, at(3, 0))
    }

    func testRejectingTheSecondQuestionChangesNothing() async {
        protectSleep()
        _ = handler.execute(.createEvent(title: "Party", start: at(2, 20), end: at(2, 22), locked: false, notes: nil))
        let o = InteractionOrchestrator(modelContext: context)
        await o.process(userInput: "Verschieb die Party auf 22 Uhr")
        o.confirm()
        o.reject()
        XCTAssertEqual(events()[0].startTime, at(2, 20))
    }

    func testDraftKeepsAnOvernightEnd() {
        let draft = ProposalDraft(json: "{\"type\":\"createEvent\",\"title\":\"Party\",\"date\":\"2027-03-01\",\"startHour\":22,\"endHour\":2}")!
        let times = draft.normalizedEventTimes
        XCTAssertEqual(times.end.timeIntervalSince(times.start), 4 * 3600)
    }

    func testSingleEventBecomesASeriesAndBack() {
        _ = handler.execute(.createEvent(title: "Kurs", start: at(2, 18), end: at(2, 19), locked: false, notes: nil))
        let id = events()[0].id
        _ = handler.execute(.repeatEvent(id: id, changes: EventChanges(title: .set("Yoga")), recurrence: .weekly))
        XCTAssertGreaterThan(events().count, 10)
        XCTAssertEqual(Set(events().map(\.title)), ["Yoga"])
        XCTAssertEqual(Set(events().map(\.seriesID)).count, 1)
        _ = handler.execute(.undo)
        XCTAssertEqual(events().count, 1)
        XCTAssertEqual(events()[0].id, id)
        XCTAssertEqual(events()[0].title, "Kurs")
        XCTAssertNil(events()[0].seriesID)
    }

    /// The alpha runs for months: one tap must still feel instant then.
    func testHalfAYearOfDataStaysFast() throws {
        for n in 0..<6 {
            let routine = Routine(title: "R\(n)", frequency: .daily, durationMinutes: 30)
            context.insert(routine)
            for day in -180..<30 {
                context.insert(RoutineOccurrence(routine: routine, scheduledDate: at(day, 8 + n), status: day < 0 ? .completed : .scheduled, completedAt: day < 0 ? at(day, 9) : nil))
            }
        }
        for n in 0..<500 { context.insert(CalendarEvent(title: "T\(n)", startTime: at(n % 210 - 180, 10), endTime: at(n % 210 - 180, 11))) }
        for n in 0..<300 { context.insert(DONNATask(title: "A\(n)")) }
        try context.save()

        func seconds(_ work: () -> Void) -> Double {
            let start = Date()
            work()
            return Date().timeIntervalSince(start)
        }
        let task = try XCTUnwrap(context.fetch(FetchDescriptor<DONNATask>()).first)
        let complete = seconds { _ = handler.execute(.completeTask(id: task.id)) }
        let occ = try XCTUnwrap(context.fetch(FetchDescriptor<RoutineOccurrence>()).first { $0.status == .scheduled })
        let routine = seconds { _ = handler.execute(.completeOccurrence(id: occ.id)) }
        let event = seconds { _ = handler.execute(.createEvent(title: "Neu", start: at(1, 15), end: at(1, 16), locked: false, notes: nil)) }
        let plan = seconds { _ = NotificationPlanner.plan(modelContext: context, settings: .init()) }
        let backup = seconds { _ = try? DONNABackup(modelContext: context).data() }
        print("SPEED task \(complete) routine \(routine) event \(event) plan \(plan) backup \(backup)")
        for (name, value) in [("task", complete), ("routine", routine), ("event", event), ("plan", plan)] {
            XCTAssertLessThan(value, 0.5, name)
        }
        XCTAssertLessThan(backup, 2)
    }
}
