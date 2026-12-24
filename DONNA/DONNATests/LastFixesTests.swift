import XCTest
import SwiftData
@testable import DONNA

// Last fixes before run 2 (docs/usertests/before-run-2.md): simple entries on the device,
// several entries on one card, SwapTalk with something new, routines. The 30 fixed everyday
// sentences are in EverydaySentencesTests.

@MainActor
final class LastFixesTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private var handler: CommandHandler { CommandHandler(modelContext: context) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }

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

    private func day(_ offset: Int, _ hour: Int = 0, _ minute: Int = 0, from base: Date = Date()) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: base)!)!
    }
    private func next(_ weekday: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        let d = (1...7).map { day($0) }.first { cal.component(.weekday, from: $0) == weekday }!
        return day(0, hour, minute, from: d)
    }
    private func chat() -> InteractionOrchestrator { InteractionOrchestrator(modelContext: context, persistsCheckIn: false) }
    @discardableResult
    private func event(_ title: String, _ start: Date, hours: Double = 1) -> CalendarEvent? {
        _ = handler.execute(.createEvent(title: title, start: start, end: start.addingTimeInterval(hours * 3600), locked: false, notes: nil))
        return all(CalendarEvent.self).first { $0.title == title && $0.startTime == start }
    }

    // MARK: - 1. Simple entries in the chat

    func testSimpleEntryBecomesACardWithoutTheModel() async {
        let c = chat()
        let before = ModelNetworkGate.blocked
        await c.process(userInput: "zahnarzt mi 8:30")
        XCTAssertEqual(ModelNetworkGate.blocked, before, "no model request")
        XCTAssertEqual(c.phase, .awaitingConsent)
        XCTAssertTrue(c.currentProposal?.contains("Zahnarzt") == true, c.currentProposal ?? "")
        c.confirm()
        XCTAssertEqual(all(CalendarEvent.self).first?.startTime, next(4, 8, 30))
    }

    func testTaskWithDeadline() async {
        let c = chat()
        await c.process(userInput: "geschenk für lea bis samstag")
        XCTAssertEqual(c.phase, .awaitingConsent)
        c.confirm()
        let task = all(DONNATask.self).first
        XCTAssertEqual(task?.title, "Geschenk für Lea")
        XCTAssertTrue(task.map { cal.isDate($0.dueDate ?? .distantPast, inSameDayAs: next(7)) } ?? false)
        XCTAssertEqual(task?.dueTimeIncluded, false)
    }

    func testExistingQuestionsStay() async {
        // „morgen uni" with a learning routine: DONNA still asks what it is.
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Lernen", frequency: .daily, preferredTimeOfDay: nil, durationMinutes: 60, category: .learning)))
        let c = chat()
        await c.process(userInput: "morgen uni 10 uhr")
        XCTAssertEqual(c.phase, .clarifying)
        XCTAssertEqual(c.currentClarification, "Lernst du dort, oder hast du eine Veranstaltung?")
        // No time: not read on the device, the existing way asks.
        XCTAssertNil(SimpleEntry.read("zahnarzt morgen"))
    }

    func testEightThirtyNextToAWeekdayIsATime() {
        let reading = SimpleEntry.read("arzt do 8.12")
        guard case .event(_, let start, _)? = reading?.items.first else { return XCTFail("not read") }
        XCTAssertEqual(start, next(5, 8, 12))
        // A real date stays a date.
        guard case .event(_, let dated, _)? = SimpleEntry.read("arzt 27.12. 9 uhr")?.items.first else { return XCTFail("date not read") }
        XCTAssertEqual(cal.component(.day, from: dated), 27)
        XCTAssertEqual(cal.component(.month, from: dated), 12)
    }

    // MARK: - 2. Several things in one message (R1-10)

    func testTwoAppointmentsOnOneCardWithOverlapPerLineAndOneUndo() async {
        event("Schule", next(4, 8))
        let c = chat()
        await c.process(userInput: "zahnarzt mi 8.30 elternabend do 19uhr")
        XCTAssertEqual(c.phase, .awaitingConsent)
        XCTAssertEqual(c.batchLines.count, 2)
        XCTAssertTrue(c.batchLines[0].warning?.contains("Schule") == true, c.batchLines[0].warning ?? "no warning")
        XCTAssertNil(c.batchLines[1].warning)
        c.confirm()
        XCTAssertEqual(all(CalendarEvent.self).count, 3)
        XCTAssertTrue(DONNAUndoManager.shared.actionLabel?.contains("Elternabend") == true, DONNAUndoManager.shared.actionLabel ?? "")
        _ = handler.execute(.undo)
        XCTAssertEqual(all(CalendarEvent.self).map(\.title), ["Schule"], "one undo takes both back")
    }

    func testLinesCanBeChangedAndRemovedAndMixed() async {
        let c = chat()
        await c.process(userInput: "zahnarzt mi 8.30 geschenk für lea bis samstag friseur fr 10 uhr")
        XCTAssertEqual(c.batchLines.count, 3)
        guard var draft = c.batchDraft(0) else { return XCTFail("no draft") }
        draft.title = "Zahnarzt Dr. Kim"
        c.applyBatchEdit(0, draft)
        XCTAssertTrue(c.batchLines[0].text.contains("Dr. Kim"))
        c.removeBatchLine(2)
        XCTAssertEqual(c.batchLines.count, 2)
        c.confirm()
        XCTAssertEqual(all(CalendarEvent.self).map(\.title), ["Zahnarzt Dr. Kim"])
        XCTAssertEqual(all(DONNATask.self).map(\.title), ["Geschenk für Lea"])
        // Removing down to one line gives an ordinary card.
        let d = chat()
        await d.process(userInput: "zahnarzt mi 8.30 elternabend do 19uhr")
        d.removeBatchLine(0)
        XCTAssertTrue(d.batchLines.isEmpty)
        XCTAssertTrue(d.currentProposal?.contains("Elternabend") == true, d.currentProposal ?? "")
    }

    func testWhatWasNotUnderstoodIsNamed() async {
        let c = chat()
        await c.process(userInput: "zahnarzt mi 8.30 elternabend do 19uhr und brille 42 abholen")
        XCTAssertEqual(c.batchLines.count, 2)
        XCTAssertEqual(c.batchUnread, ["brille 42 abholen"])
    }

    func testTheModelsSingleAnswerIsCompleted() {
        let zahnarzt = SimpleEntry.json(.event("Zahnarzt", next(4, 8, 30), next(4, 9, 30)))
        // The model only answered the dentist: the parents' evening comes onto the card.
        let rest = SimpleEntry.complement(of: zahnarzt, text: "zahnarzt mi 8.30 elternabend do 19uhr")
        XCTAssertEqual(rest?.items.count, 1)
        XCTAssertTrue(rest?.items.first?.contains("Elternabend") == true)
        // A part the device cannot read is named.
        let named = SimpleEntry.complement(of: zahnarzt, text: "zahnarzt mi 8.30 und meeting mit dem team freitag nachmittag")
        XCTAssertEqual(named?.unread, ["meeting mit dem team freitag nachmittag"])
        // An ordinary sentence is left alone.
        XCTAssertNil(SimpleEntry.complement(of: zahnarzt, text: "ich hab morgen um 10 zahnarzt"))
        XCTAssertNil(SimpleEntry.complement(of: zahnarzt, text: "zahnarzt mi 8.30"))
    }

    func testBatchIsAllOrNothing() {
        let first = event("Vorher", day(1, 9))
        XCTAssertNotNil(first)
        let label = DONNAUndoManager.shared.actionLabel
        let result = handler.execute(.batch([
            .createEvent(title: "Neu", start: day(2, 9), end: day(2, 10), locked: false, notes: nil),
            .deleteEvent(id: UUID()),
        ]))
        if case .success = result { XCTFail("must fail") }
        XCTAssertEqual(all(CalendarEvent.self).map(\.title), ["Vorher"], "nothing half done")
        XCTAssertEqual(DONNAUndoManager.shared.actionLabel, label, "the earlier undo stays")
    }
}

// MARK: - 3. SwapTalk: something new after „aber/dafür" never moves the old entry

extension LastFixesTests {
    func testSomethingNewNeverMovesTheOldAppointment() async {
        let lecture = event("Vorlesung", day(1, 10), hours: 2)
        let c = chat()
        await c.process(userInput: "hab morgen keine vorlesung, aber um 15 uhr zahnarzt")
        XCTAssertEqual(c.currentProposal, "Statt „Vorlesung“ lieber „Zahnarzt“?")
        XCTAssertEqual(c.batchLines.map(\.canChange), [false, true])
        XCTAssertTrue(c.batchLines[0].text.contains("streichen"), c.batchLines[0].text)
        c.confirm()
        XCTAssertFalse(all(CalendarEvent.self).contains { $0.id == lecture?.id }, "the lecture is gone for that day")
        let dentist = all(CalendarEvent.self).first { $0.title == "Zahnarzt" }
        XCTAssertEqual(dentist?.startTime, day(1, 15))
        // One undo brings the lecture back and takes the dentist away.
        _ = handler.execute(.undo)
        XCTAssertEqual(all(CalendarEvent.self).map(\.title), ["Vorlesung"])
        XCTAssertEqual(all(CalendarEvent.self).first?.startTime, day(1, 10))
    }

    func testSomethingNewSkipsTheRoutineForThatDay() async {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Gym", frequency: .daily, preferredTimeOfDay: day(0, 17), durationMinutes: 60, category: .sport)))
        let today = all(RoutineOccurrence.self).first { cal.isDate($0.scheduledDate, inSameDayAs: day(1)) }
        let c = chat()
        await c.process(userInput: "morgen kein gym, dafür fußball um 18")
        XCTAssertEqual(c.currentProposal, "Statt „Gym“ lieber „Fußball“?")
        XCTAssertTrue(c.batchLines.first?.text.contains("auslassen") == true, c.batchLines.first?.text ?? "")
        c.confirm()
        XCTAssertNotNil(today)
        XCTAssertEqual(all(RoutineOccurrence.self).first { $0.id == today?.id }?.status, .skipped)
        XCTAssertEqual(all(RoutineOccurrence.self).first { $0.id == today?.id }.map { cal.component(.hour, from: $0.scheduledDate) }, 17, "not moved")
        XCTAssertEqual(all(CalendarEvent.self).first?.title, "Fußball")
        XCTAssertEqual(all(CalendarEvent.self).first?.startTime, day(1, 18))
    }

    func testMovingTheSameThingStillWorksAndUnknownOldOneOffersOnlyTheNew() async {
        let thursday = next(5, 18)
        let shift = event("Schicht", thursday, hours: 4)
        let c = chat()
        await c.process(userInput: "hab do keine schicht, dafür fr 15-20")
        XCTAssertTrue(c.currentProposal?.contains("verschieben") == true, c.currentProposal ?? "")
        c.confirm()
        XCTAssertEqual(all(CalendarEvent.self).first { $0.id == shift?.id }?.startTime, next(6, 15))
        // Nothing called „Training": only the new one.
        let d = chat()
        await d.process(userInput: "morgen kein training, dafür kino um 20 uhr")
        XCTAssertTrue(d.batchLines.isEmpty)
        XCTAssertTrue(d.currentProposal?.contains("Kino") == true, d.currentProposal ?? "")
        XCTAssertTrue(d.pendingProposalJSON?.contains("createEvent") == true)
    }

    func testNewThingWords() {
        XCTAssertEqual(SwapTalk.newThing(in: " um 15 uhr zahnarzt", instead: "vorlesung"), "Zahnarzt")
        XCTAssertEqual(SwapTalk.newThing(in: " fußball um 18", instead: "gym"), "Fußball")
        XCTAssertNil(SwapTalk.newThing(in: " fr 15-20", instead: "schicht"))
        XCTAssertNil(SwapTalk.newThing(in: " freitag die schicht um 15", instead: "schicht"))
        XCTAssertNil(SwapTalk.newThing(in: " am samstag", instead: "training"))
    }
}
