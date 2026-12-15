import XCTest
import SwiftData
@testable import DONNA

/// Changing existing entries by talking about them.
@MainActor
final class EntryTalkTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    /// Tuesday, 15.12.2026, 12:00
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12))! }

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

    override func tearDown() async throws { AppRouter.shared.subject = nil }

    private func parse(_ text: String) -> EntryChange? { EntryChange.parse(text, entryStart: now, now: now) }
    private func dec(_ day: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day))! }
    private func at(_ day: Int, _ hour: Int) -> Date {
        cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
    }
    private func events() -> [CalendarEvent] { (try? context.fetch(FetchDescriptor<CalendarEvent>())) ?? [] }
    private func tasks() -> [DONNATask] { (try? context.fetch(FetchDescriptor<DONNATask>())) ?? [] }
    private func addEvent(_ title: String, _ start: Date, minutes: Int = 60) {
        context.insert(CalendarEvent(title: title, startTime: start, endTime: start.addingTimeInterval(TimeInterval(minutes * 60))))
        try? context.save()
    }

    // MARK: Rules

    func testDaysAndTimes() {
        XCTAssertEqual(parse("auf Freitag 14 Uhr"), EntryChange(action: .move, day: dec(18), hour: 14, minute: 0))
        XCTAssertEqual(parse("Auf morgen"), EntryChange(action: .move, day: dec(16)))
        XCTAssertEqual(parse("verschieb das auf übermorgen um 9"), EntryChange(action: .move, day: dec(17), hour: 9, minute: 0))
        XCTAssertEqual(parse("von Mittwoch auf Donnerstag"), EntryChange(action: .move, day: dec(17)))
        XCTAssertEqual(parse("auf den 20.12. um 16:30"), EntryChange(action: .move, day: dec(20), hour: 16, minute: 30))
        XCTAssertEqual(parse("auf den 24. Dezember"), EntryChange(action: .move, day: dec(24)))
        XCTAssertEqual(parse("auf halb acht abends"), EntryChange(action: .move, hour: 19, minute: 30))
        XCTAssertEqual(parse("auf Dienstag"), EntryChange(action: .move, day: dec(22)))
        XCTAssertEqual(parse("lieber auf 15 Uhr 30"), EntryChange(action: .move, hour: 15, minute: 30))
    }

    func testShiftsAndLengths() {
        XCTAssertEqual(parse("Eine Stunde später")?.shiftMinutes, 60)
        XCTAssertEqual(parse("30 Minuten früher")?.shiftMinutes, -30)
        XCTAssertEqual(parse("eine halbe Stunde später")?.shiftMinutes, 30)
        XCTAssertEqual(parse("zwei Tage nach hinten")?.shiftMinutes, 2880)
        XCTAssertEqual(parse("eine Woche später")?.shiftMinutes, 10_080)
        XCTAssertEqual(parse("dauert nur 45 Minuten")?.durationMinutes, 45)
    }

    func testOtherActions() {
        XCTAssertEqual(parse("Absagen")?.action, .delete)
        XCTAssertEqual(parse("sag das bitte ab")?.action, .delete)
        XCTAssertEqual(parse("ist erledigt")?.action, .complete)
        XCTAssertEqual(parse("Heute auslassen")?.action, .skip)
        XCTAssertEqual(parse("umbenennen in „Zahnarzt Kontrolle“"), EntryChange(action: .rename, title: "Zahnarzt Kontrolle"))
        XCTAssertNil(parse("was war das nochmal"))
        XCTAssertNotEqual(parse("ist noch nicht erledigt")?.action, .complete)
        XCTAssertNotEqual(parse("bitte nicht löschen")?.action, .delete)
    }

    // MARK: Finding

    func testFindsTheMentionedEntry() {
        addEvent("Zahnarzt", at(2, 10))
        addEvent("Arbeit", at(1, 9))
        XCTAssertEqual(EntryTalk.mentionedEntry(in: "Verschieb den Zahnarzt auf Freitag", modelContext: context)?.subject.title, "Zahnarzt")
        XCTAssertNil(EntryTalk.mentionedEntry(in: "Trag Zahnarzt morgen um 10 ein", modelContext: context))
        XCTAssertNil(EntryTalk.mentionedEntry(in: "Wann ist der Zahnarzt?", modelContext: context))
        XCTAssertNil(EntryTalk.mentionedEntry(in: "Verschieb die Bandprobe auf Freitag", modelContext: context))
    }

    func testOlderEntriesAreNotMeant() {
        addEvent("Zahnarzt", at(-5, 10))
        XCTAssertNil(EntryTalk.mentionedEntry(in: "Verschieb den Zahnarzt auf Freitag", modelContext: context))
    }

    // MARK: Through the chat

    func testMovingAnEventAsksFirstAndKeepsItsLength() async {
        addEvent("Zahnarzt", at(2, 10), minutes: 45)
        let o = InteractionOrchestrator(modelContext: context)
        await o.process(userInput: "Verschieb den Zahnarzt auf morgen um 14 Uhr")
        XCTAssertEqual(o.phase, .awaitingConsent)
        XCTAssertTrue(o.currentProposal?.contains("14:00–14:45 Uhr") == true, o.currentProposal ?? "")
        XCTAssertEqual(events()[0].startTime, at(2, 10), "nothing changes before the confirmation")
        o.confirm()
        XCTAssertEqual(events().count, 1)
        XCTAssertEqual(events()[0].startTime, at(1, 14))
        XCTAssertEqual(events()[0].endTime, at(1, 14).addingTimeInterval(45 * 60))
    }

    func testDeletingAnEventCanBeUndone() async {
        addEvent("Zahnarzt", at(2, 10))
        let o = InteractionOrchestrator(modelContext: context)
        await o.process(userInput: "Sag den Zahnarzt ab")
        o.confirm()
        XCTAssertTrue(events().isEmpty)
        try? DONNAUndoManager.shared.undo(context: context)
        XCTAssertEqual(events().first?.title, "Zahnarzt")
    }

    func testChosenTaskNeedsNoTitle() async {
        _ = CommandHandler(modelContext: context).execute(.createTask(title: "Steuer", dueDate: nil, priority: .none))
        AppRouter.shared.subject = ChatSubject(kind: .task, id: tasks()[0].id, title: "Steuer")
        let o = InteractionOrchestrator(modelContext: context)
        await o.process(userInput: "Auf morgen um 15 Uhr")
        o.confirm()
        XCTAssertEqual(tasks()[0].dueDate, at(1, 15))
        XCTAssertTrue(tasks()[0].dueTimeIncluded)
        XCTAssertNil(AppRouter.shared.subject)
    }

    func testCompletingATaskByName() async {
        _ = CommandHandler(modelContext: context).execute(.createTask(title: "Hausarbeit", dueDate: nil, priority: .none))
        let o = InteractionOrchestrator(modelContext: context)
        await o.process(userInput: "Hausarbeit ist erledigt")
        o.confirm()
        XCTAssertEqual(tasks()[0].status, .completed)
    }

    func testRoutineTimeChangesForGood() async {
        _ = CommandHandler(modelContext: context).execute(.createRoutine(definition: RoutineDefinition(title: "Joggen", frequency: .daily, preferredTimeOfDay: at(0, 7), durationMinutes: 30, category: .sleep)))
        let o = InteractionOrchestrator(modelContext: context)
        await o.process(userInput: "Verschieb Joggen auf 18 Uhr")
        o.confirm()
        let routine = ((try? context.fetch(FetchDescriptor<Routine>())) ?? [])[0]
        XCTAssertEqual(routine.preferredTimeOfDay.map { cal.component(.hour, from: $0) }, 18)
        XCTAssertEqual(routine.title, "Joggen")
        XCTAssertEqual(routine.frequency, .daily)
    }

    func testModelRequestNeverContainsTheTitle() {
        let text = EntryTalk.withoutTitle("Zahnarzt irgendwann nach Weihnachten", "Zahnarzt")
        let r = EntryChange.request(text: text, kind: .event, start: now, durationMinutes: 60, now: now)
        XCTAssertFalse((r.system + r.turns.map(\.text).joined()).contains("Zahnarzt"))
    }
}
