import XCTest
import SwiftData
@testable import DONNA

@MainActor
final class LearnTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var handler: CommandHandler { CommandHandler(modelContext: context) }
    private let cal = Calendar.current
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
    }
    private func clocks(_ s: LearnSession) -> [String] { s.breaks.map(DayPlan.clock) }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        _ = LearnBoard.shared
        LearnStore.save([])
        DONNAUndoManager.shared.clear()
    }

    private func session() -> LearnSession { LearnSession(id: UUID(), title: "Lernen", start: at(15), end: at(19)) }

    /// „15 bis 19 Uhr, um 16 Uhr schon eine Pause: erst 90 Minuten danach wieder erinnern."
    func testEarlyBreakStartsTheNinetyMinutesAgain() {
        var s = session()
        XCTAssertEqual(clocks(s), ["16:30", "18:15"])
        s.apply(.pause, at: at(16))
        XCTAssertTrue(s.isPaused)
        XCTAssertEqual(clocks(s), [])
        XCTAssertEqual(LearnControl.notifications(for: [s], now: at(16)).map { [$0.title, DayPlan.clock($0.date)] }, [["Pause vorbei?", "16:15"]])
        s.apply(.resume, at: at(16, 15))
        XCTAssertEqual(clocks(s), ["17:45"])
        XCTAssertEqual(LearnControl.notifications(for: [s], now: at(16, 15)).map(\.title), ["Zeit für eine Pause"])
        XCTAssertEqual(s.focusMinutes(until: at(19)), 225)
    }

    func testLaterLongerQuietAndOutsideTheBlock() {
        var s = session()
        s.apply(.pause, at: at(14))
        XCTAssertFalse(s.isPaused, "not started yet")
        s.apply(.later, at: at(16, 30))
        XCTAssertEqual(clocks(s), ["16:45", "18:30"])
        s.apply(.pause, at: at(16, 45))
        s.apply(.pause, at: at(16, 46))
        XCTAssertEqual(s.pauses.count, 1, "a second tap changes nothing")
        s.apply(.longer, at: at(17))
        XCTAssertEqual(s.pauseUntil.map(DayPlan.clock), "17:10")
        s.apply(.resume, at: at(17, 10))
        s.apply(.quiet(true), at: at(17, 10))
        XCTAssertEqual(clocks(s), [])
    }

    func testPlanDecidesButBreaksStay() {
        let now = at(0, 5)
        _ = handler.execute(.createEvent(title: "Lernen Statistik", start: at(15), end: at(19), locked: false, notes: nil))
        _ = handler.execute(.createEvent(title: "Kino", start: at(20), end: at(22), locked: false, notes: nil))
        let blocks = LearnBoard.blocks(modelContext: context, now: now)
        XCTAssertEqual(blocks.map(\.title), ["Lernen Statistik"])
        var old = blocks
        old[0].apply(.pause, at: at(16))
        var moved = blocks
        moved[0].end = at(20)
        let merged = LearnStore.merged(moved, into: old)
        XCTAssertEqual(merged[0].pauses.count, 1)
        XCTAssertEqual(merged[0].end, at(20))
        XCTAssertTrue(LearnStore.merged([], into: old).isEmpty, "deleted in the plan")
    }

    func testRoutineCountsUntilItIsDone() {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Vokabeln", frequency: .daily, preferredTimeOfDay: at(15), durationMinutes: 120, category: .learning)))
        XCTAssertFalse(LearnBoard.blocks(modelContext: context, now: at(0, 5)).isEmpty)
    }

    /// The store the lock-screen button writes to.
    func testControlChangesTheStore() async {
        let now = Date()
        let s = LearnSession(id: UUID(), title: "Lernen", start: now.addingTimeInterval(-3600), end: now.addingTimeInterval(3 * 3600))
        LearnStore.save([s])
        await LearnControl.apply(.pause, to: s.id, now: now)
        XCTAssertTrue(LearnStore.load()[0].isPaused)
        await LearnControl.apply(LearnControl.change(for: LearnControl.resumeAction)!, to: s.id, now: now.addingTimeInterval(60))
        XCTAssertFalse(LearnStore.load()[0].isPaused)
    }

    // MARK: Hints on their tab

    func testTabHintStaysOutOfTheChatAndIsSettledThere() {
        let action = HintAction.command("Aufgabe anlegen", ["type": "createTask", "title": "Steuer", "priority": "none"])
        _ = handler.execute(.postAssistantMessage(content: "?", outputType: .proposal, isLocalOnly: true,
                                                  actionsJSON: HintPayload(kind: .checkup, actions: [action]).json, tab: AppTab.tasks.rawValue))
        let all = { (try? self.context.fetch(FetchDescriptor<ChatMessage>())) ?? [] }
        let message = all()[0]
        XCTAssertTrue(message.isRead, "no number on the chat")
        XCTAssertNil(InteractionOrchestrator(modelContext: context).perform(action, on: message))
        XCTAssertEqual(all().count, 1, "no answer in the chat")
        XCTAssertNil(message.actionsJSON)
        XCTAssertEqual(try? context.fetchCount(FetchDescriptor<DONNATask>()), 1)
    }

    func testEveryKindHasItsPlace() {
        func tab(_ key: String, _ kind: HintKind) -> AppTab? { Hint(key: key, kind: kind, text: "", actions: []).tab }
        XCTAssertEqual(tab("conflict_overlap_x", .conflict), .calendar)
        XCTAssertEqual(tab("sport_rest_x", .sport), .routines)
        XCTAssertEqual(tab("twice_x", .routine), .routines)
        XCTAssertEqual(tab("same_x", .routine), .calendar)
        XCTAssertEqual(tab("someday_stack_x", .someday), .tasks)
        XCTAssertNil(tab("recovery_pattern_x", .recovery))
    }
}
