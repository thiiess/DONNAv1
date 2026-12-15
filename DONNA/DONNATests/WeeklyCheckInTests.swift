import XCTest
import SwiftData
@testable import DONNA

@MainActor
final class WeeklyCheckInTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!
    private var orchestrator: InteractionOrchestrator!
    private let cal = Calendar.current

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
        orchestrator = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
    }

    /// Daily routine with 6 past days (the first `done` completed) and 14 days ahead.
    @discardableResult
    private func addRoutine(_ title: String, done: Int, hour: Int = 17, minutes: Int = 60) -> Routine {
        let today = cal.startOfDay(for: Date())
        func at(_ day: Int) -> Date {
            cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: day, to: today)!)!
        }
        let routine = Routine(title: title, frequency: .daily, preferredTimeOfDay: at(0), durationMinutes: minutes)
        context.insert(routine)
        for day in (-6 ... -1) {
            context.insert(RoutineOccurrence(routine: routine, scheduledDate: at(day), status: day + 6 < done ? .completed : .scheduled))
        }
        for day in 1...14 { context.insert(RoutineOccurrence(routine: routine, scheduledDate: at(day))) }
        try? context.save()
        return routine
    }

    private func say(_ text: String) async { await orchestrator.process(userInput: text) }
    private func futureDays(_ r: Routine) -> [Date] { r.occurrences.filter { $0.scheduledDate > Date() && $0.status == .scheduled }.map(\.scheduledDate) }

    func testWholeConversationChangesTimeOnlyAfterConsent() async {
        let sport = addRoutine("Sport", done: 1)
        addRoutine("Lesen", done: 6)
        await say("Check-in")
        XCTAssertTrue(orchestrator.currentClarification?.contains("Sport 1 von 6") == true, orchestrator.currentClarification ?? "nil")
        await say("Feste Zeiten")
        XCTAssertTrue(orchestrator.currentClarification?.contains("Sport hat 1 von 6 Mal stattgefunden") == true)
        await say("Falsche Uhrzeit")
        XCTAssertTrue(orchestrator.quickReplies.contains("Um 19:00"), "\(orchestrator.quickReplies)")
        await say("Um 19:00")
        XCTAssertEqual(orchestrator.phase, .awaitingConsent)
        XCTAssertEqual(cal.component(.hour, from: sport.preferredTimeOfDay!), 17, "nothing changes before consent")
        orchestrator.confirm()
        XCTAssertEqual(cal.component(.hour, from: sport.preferredTimeOfDay!), 19)
        XCTAssertNil(orchestrator.checkIn, "Lesen ran fine, so the check-in is over")
        XCTAssertEqual(orchestrator.phase, .idle)
    }

    func testDecliningKeepsRoutineAndMovesOn() async {
        let sport = addRoutine("Sport", done: 0)
        addRoutine("Lernen", done: 2)
        await say("check-in")
        await say("Weiß nicht")
        await say("zu lang")
        await say("Nur 30 Minuten")
        orchestrator.reject()
        XCTAssertEqual(sport.durationMinutes, 60)
        let last = ((try? context.fetch(FetchDescriptor<ChatMessage>(sortBy: [SortDescriptor(\.timestamp)]))) ?? []).last
        XCTAssertTrue(last?.content.contains("Lernen hat 2 von 6") == true, last?.content ?? "nil")
        XCTAssertEqual(last?.isLocalOnly, true)
    }

    func testTypedTimeSkipsAhead() async {
        addRoutine("Sport", done: 0)
        await say("Check-in"); await say("Weiß nicht")
        await say("18:30 wäre besser")
        XCTAssertEqual(orchestrator.phase, .awaitingConsent)
        XCTAssertTrue(orchestrator.currentProposal?.contains("18:30") == true)
    }

    func testCanBeLeftAtAnyStep() async {
        addRoutine("Sport", done: 0)
        let steps = ["Weiß nicht", "Zu oft"]
        for count in 0...steps.count {
            await say("Check-in")
            for step in steps.prefix(count) { await say(step) }
            XCTAssertNotNil(orchestrator.checkIn)
            XCTAssertTrue(orchestrator.quickReplies.contains(WeeklyCheckIn.laterLabel))
            await say(WeeklyCheckIn.laterLabel)
            XCTAssertNil(orchestrator.checkIn)
            XCTAssertTrue(orchestrator.quickReplies.isEmpty)
        }
    }

    func testOtherRequestsLeaveTheCheckIn() async {
        addRoutine("Sport", done: 0)
        for text in ["Was steht heute an?", "Termin morgen 18 Uhr Friseur", "Trag Zahnarzt ein"] {
            XCTAssertTrue(WeeklyCheckIn.isUnrelated(text), text)
        }
        for text in ["Termine kamen dazwischen", "Ich war müde", "Zu viel Arbeit", "Um 19:00"] {
            XCTAssertFalse(WeeklyCheckIn.isUnrelated(text), text)
        }
        await say("Check-in")
        XCTAssertFalse(orchestrator.staysLocal("Termin morgen 18 Uhr Friseur"))
        await say("Was steht heute an?")
        XCTAssertNil(orchestrator.checkIn)
    }

    func testCrisisMessageWinsOverCheckIn() async {
        addRoutine("Sport", done: 0)
        await say("Check-in")
        await say("Ich will nicht mehr leben")
        XCTAssertEqual(orchestrator.lastAssistantMessage, CrisisSupport.answer)
        XCTAssertNil(orchestrator.checkIn)
        XCTAssertTrue(orchestrator.staysLocal("Ich will nicht mehr leben"))
    }

    func testRarerRoutineDropsWeekendsAndUndoRestoresThem() async {
        let sport = addRoutine("Sport", done: 0)
        let before = Set(futureDays(sport))
        await say("Check-in"); await say("Weiß nicht"); await say("Zu oft"); await say("Nur werktags")
        orchestrator.confirm()
        XCTAssertEqual(sport.frequency, .weekdays)
        XCTAssertFalse(futureDays(sport).isEmpty)
        XCTAssertFalse(futureDays(sport).contains { cal.isDateInWeekend($0) })
        _ = CommandHandler(modelContext: context).execute(.undo)
        try? context.save()
        XCTAssertEqual(sport.frequency, .daily)
        let after = ((try? context.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).filter { $0.scheduledDate > Date() }.map(\.scheduledDate)
        XCTAssertEqual(Set(after), before)
        XCTAssertEqual(after.count, before.count)
    }

    func testSuggestedTimesAvoidBusySlotsAndNight() {
        let sport = addRoutine("Sport", done: 0, hour: 20)
        for day in 1...5 {
            let start = cal.date(bySettingHour: 18, minute: 0, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
            context.insert(CalendarEvent(title: "Uni", startTime: start, endTime: start.addingTimeInterval(3600)))
        }
        let labels = WeeklyCheckIn.adjustments(for: sport, reason: .time, modelContext: context).compactMap(\.hour)
        XCTAssertFalse(labels.contains(18), "\(labels)")
        XCTAssertFalse(labels.contains { $0 >= 22 || $0 < 7 })
        XCTAssertEqual(labels.count, 2)
    }

    func testNothingToAdjustEndsCalmly() async {
        addRoutine("Lesen", done: 6)
        await say("Check-in"); await say("Feste Zeiten")
        XCTAssertNil(orchestrator.checkIn)
        XCTAssertEqual(orchestrator.phase, .idle)
    }

    func testWeeklySummaryOffersCheckInAndStaysLocal() async throws {
        addRoutine("Sport", done: 2)
        let text = ProactiveMonitor().buildWeeklySummaryText(modelContext: context)
        let message = ChatMessage(role: .assistant, content: text)
        XCTAssertTrue(ProactiveMonitor.isWeeklySummary(message))
        await orchestrator.process(userInput: "Ja gern", conversationHistory: [message])
        XCTAssertNotNil(orchestrator.checkIn)
    }
}
