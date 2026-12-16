import XCTest
import SwiftData
@testable import DONNA

/// Changing a whole series, and entries over several days.
@MainActor
final class SeriesAndMultiDayTests: XCTestCase {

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
    private func makeSeries() { _ = handler.execute(.createEventSeries(title: "Fußball", start: at(2, 18), end: at(2, 20), locked: false, notes: nil, recurrence: .weekly)) }
    private func makeHoliday() { _ = handler.execute(.createEvent(title: "Urlaub", start: cal.startOfDay(for: at(3, 0)), end: CalendarEvent.endOfDay(at(6, 0)), locked: false, notes: nil)) }

    func testSeriesChangeAppliesFromTheEditedInstanceOn() {
        makeSeries()
        let before = events().map(\.startTime)
        let second = events()[1]
        _ = handler.execute(.updateEventSeries(from: second.id, changes: EventChanges(
            title: .set("Training"), startTime: .set(at(10, 19)), endTime: .set(at(10, 20)))))
        let after = events()
        XCTAssertEqual(after.count, before.count)
        XCTAssertEqual(after[0].startTime, before[0])
        XCTAssertEqual(after[0].title, "Fußball")
        for (old, event) in zip(before, after).dropFirst() {
            XCTAssertEqual(event.title, "Training")
            XCTAssertEqual(cal.component(.hour, from: event.startTime), 19)
            XCTAssertEqual(event.endTime.timeIntervalSince(event.startTime), 3600)
            XCTAssertEqual(cal.dateComponents([.day], from: cal.startOfDay(for: old), to: cal.startOfDay(for: event.startTime)).day, 1)
        }
    }

    func testSeriesChangeCanBeUndoneAndKeepsItsWeekday() {
        makeSeries()
        let before = events().map(\.startTime)
        _ = handler.execute(.updateEventSeries(from: events()[0].id, changes: EventChanges(startTime: .set(at(4, 18)), endTime: .set(at(4, 20)))))
        _ = handler.execute(.undo)
        XCTAssertEqual(events().map(\.startTime), before)
        _ = handler.execute(.extendEventSeries)
        XCTAssertEqual(Set(events().map { cal.component(.weekday, from: $0.startTime) }).count, 1)
    }

    func testBlockedSeriesChangeChangesNothing() {
        makeSeries()
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7)))
        let before = events().map(\.startTime)
        let result = handler.execute(.updateEventSeries(from: events()[0].id, changes: EventChanges(startTime: .set(at(2, 5)), endTime: .set(at(2, 6)))))
        guard case .blocked = result else { return XCTFail("expected a block") }
        XCTAssertEqual(events().map(\.startTime), before)
    }

    func testHolidayShowsOnEveryDayAndBlocksNothing() {
        makeHoliday()
        let holiday = events()[0]
        XCTAssertEqual((1...8).filter { holiday.occurs(on: at($0, 12)) }, [3, 4, 5, 6])
        XCTAssertTrue(holiday.isMultiDay)
        let result = handler.execute(.createEvent(title: "Arzt", start: at(4, 10), end: at(4, 11), locked: false, notes: nil))
        guard case .success(let warning) = result else { return XCTFail("\(result)") }
        XCTAssertNil(warning)
    }

    func testMovingAHolidayByChatKeepsItsLength() async {
        makeHoliday()
        let o = InteractionOrchestrator(modelContext: context)
        await o.process(userInput: "Verschieb den Urlaub zwei Tage nach hinten")
        XCTAssertEqual(o.phase, .awaitingConsent)
        o.confirm()
        XCTAssertEqual(events()[0].startTime, cal.startOfDay(for: at(5, 0)))
        XCTAssertEqual(events()[0].endTime, CalendarEvent.endOfDay(at(8, 0)))
    }

    func testEditingTheProposalKeepsTheLastDay() {
        let json = "{\"type\":\"createEvent\",\"title\":\"Urlaub\",\"date\":\"2027-03-01\",\"endDate\":\"2027-03-05\",\"isAllDay\":true}"
        var draft = ProposalDraft(json: json)!
        draft.date = DateFormatter.isoDate.date(from: "2027-03-03")!
        XCTAssertTrue(draft.json()!.contains("\"endDate\":\"2027-03-07\""))
        XCTAssertTrue(draft.summary.contains("bis Sonntag, 7. März"), draft.summary)
    }
}
