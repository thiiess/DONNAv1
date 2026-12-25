import XCTest
import SwiftData
@testable import DONNA

// A2 before run 3: open points from before-run-3.md. Fixed clock (today 17:10), no Gemini.

@MainActor
final class BeforeRun3PartATests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private let now = Calendar.current.date(bySettingHour: 17, minute: 10, second: 0, of: Date())!
    private var handler: CommandHandler { CommandHandler(modelContext: context, now: { [now] in now }) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func chat() -> InteractionOrchestrator {
        InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { [now] in now })
    }
    private func at(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: now)!)!
    }
    private var toModel: Int { ModelNetworkGate.blocked }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
        AppRouter.shared.subject = nil
        try XCTSkipIf(ModelNetworkGate.isOpen, "eval run: these tests must never reach Gemini")
    }

    // MARK: - Lernen is already planned tomorrow

    /// Lernen every day at 18:00 for two hours; today's block is still ahead.
    private func learning() {
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: at(0, 18), durationMinutes: 120, category: .learning, startDate: at(0, 0))))
        DONNAUndoManager.shared.clear()
    }
    private func blocks(on offset: Int) -> [RoutineOccurrence] {
        all(RoutineOccurrence.self).filter { $0.status == .scheduled && cal.isDate($0.scheduledDate, inSameDayAs: at(offset, 12)) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    func testAlreadyPlanned_SaysItPlainlyWithAFreeTime() async {
        learning()
        let before = toModel
        let chat = chat()
        await chat.process(userInput: "verschieb das lernen auf morgen")
        XCTAssertEqual(toModel, before)
        XCTAssertEqual(chat.phase, .awaitingConsent)
        let text = chat.currentProposal ?? ""
        XCTAssertTrue(text.hasPrefix("Morgen lernst du schon um 18:00. Den Block von heute zusätzlich um "), text)
        XCTAssertNil(chat.proposalWarning, "the offered time is free")
        XCTAssertEqual(chat.alternative?.label, "Heute einfach auslassen")
        chat.confirm()
        let tomorrow = blocks(on: 1)
        XCTAssertEqual(tomorrow.count, 2)
        XCTAssertTrue(blocks(on: 0).isEmpty)
        // Free means: no overlap with the other block and not in the night.
        let extra = tomorrow[0]
        XCTAssertLessThanOrEqual(extra.scheduledDate.addingTimeInterval(120 * 60), tomorrow[1].scheduledDate)
        XCTAssertGreaterThanOrEqual(cal.component(.hour, from: extra.scheduledDate), 7)
        XCTAssertTrue(text.contains(FlexibleTime.clock(extra.scheduledDate)), text)
    }

    func testAlreadyPlanned_SkipTodayIsTheSecondWay() async {
        learning()
        let chat = chat()
        await chat.process(userInput: "verschieb das lernen auf morgen")
        let todayID = blocks(on: 0).first?.id
        chat.useAlternative()
        XCTAssertEqual(chat.phase, .idle)
        XCTAssertEqual(all(RoutineOccurrence.self).first { $0.id == todayID }?.status, .skipped)
        XCTAssertEqual(blocks(on: 1).count, 1, "nothing moved to tomorrow")
        _ = handler.execute(.undo)
        XCTAssertEqual(all(RoutineOccurrence.self).first { $0.id == todayID }?.status, .scheduled)
    }

    func testAlreadyPlanned_TheOfferedTimeAvoidsAppointments() async {
        learning()
        _ = handler.execute(.createEvent(title: "Arbeit", start: at(1, 8), end: at(1, 16, 30), locked: false, notes: nil))
        let chat = chat()
        await chat.process(userInput: "verschieb das lernen auf morgen")
        XCTAssertTrue(chat.currentProposal?.contains("zusätzlich um 20:30") == true, chat.currentProposal ?? "")
        chat.confirm()
        guard let extra = blocks(on: 1).first(where: { cal.component(.hour, from: $0.scheduledDate) != 18 }) else { return XCTFail(chat.currentProposal ?? "") }
        let end = extra.scheduledDate.addingTimeInterval(120 * 60)
        XCTAssertTrue(end <= at(1, 8) || extra.scheduledDate >= at(1, 16, 30), "work: \(extra.scheduledDate)")
        XCTAssertTrue(end <= at(1, 18) || extra.scheduledDate >= at(1, 20), "other block: \(extra.scheduledDate)")
        XCTAssertLessThanOrEqual(end, at(1, 23), "not into the night")
    }

    func testAlreadyPlanned_NothingFreeOnlyOffersToSkip() async {
        learning()
        _ = handler.execute(.createEvent(title: "Ausflug", start: at(1, 7), end: at(1, 17, 50), locked: false, notes: nil))
        _ = handler.execute(.createEvent(title: "Kino", start: at(1, 20), end: at(1, 23), locked: false, notes: nil))
        let chat = chat()
        await chat.process(userInput: "verschieb das lernen auf morgen")
        XCTAssertEqual(chat.currentProposal, "Morgen lernst du schon um 18:00. Daneben ist an dem Tag nichts mehr frei. „Lernen“ heute auslassen?")
        chat.confirm()
        XCTAssertEqual(blocks(on: 1).count, 1)
        XCTAssertTrue(blocks(on: 0).isEmpty)
    }

    func testAlreadyPlanned_ANamedHourIsKept() async {
        learning()
        let chat = chat()
        await chat.process(userInput: "verschieb das lernen auf morgen 14 uhr")
        XCTAssertFalse(chat.currentProposal?.contains("schon um") == true, chat.currentProposal ?? "")
        XCTAssertTrue(chat.currentProposal?.contains("14:00") == true, chat.currentProposal ?? "")
    }

    func testAlreadyPlanned_OtherRoutinesAreNamed() async {
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Sport", frequency: .daily, preferredTimeOfDay: at(0, 18), durationMinutes: 60, category: .sport, startDate: at(0, 0))))
        let chat = chat()
        await chat.process(userInput: "verschieb den sport auf morgen")
        XCTAssertTrue(chat.currentProposal?.hasPrefix("Morgen steht „Sport“ schon um 18:00 an.") == true, chat.currentProposal ?? "")
    }

    // MARK: - „erinner mich morgen um 9 an …"

    private func reminder(_ text: String) async -> DONNATask? {
        for task in all(DONNATask.self) { context.delete(task) }
        let before = toModel
        let chat = chat()
        await chat.process(userInput: text)
        XCTAssertEqual(toModel, before, "went to the model: \(text)")
        XCTAssertEqual(chat.phase, .awaitingConsent, text)
        chat.confirm()
        return all(DONNATask.self).first
    }

    func testReminder_BecomesATaskWithATime() async {
        let cases: [(String, String, Date)] = [
            ("erinner mich morgen um 9 an den anruf bei oma", "Anruf bei Oma", at(1, 9)),
            ("Können Sie mich bitte morgen um 9 an den Anruf bei meiner Tochter erinnern?", "Anruf bei meiner Tochter", at(1, 9)),
            ("erinnere mich bitte morgen um 9 daran, die miete zu überweisen", "Miete überweisen", at(1, 9)),
            ("erinner mich an die miete morgen um 9:30", "Miete", at(1, 9, 30)),
            ("Kannst du mich übermorgen um 14 Uhr an die Physio erinnern?", "Physio", at(2, 14)),
            ("erinner mich heute um 20 uhr an den müll", "Müll", at(0, 20)),
        ]
        for (text, title, due) in cases {
            let task = await reminder(text)
            XCTAssertEqual(task?.title, title, text)
            XCTAssertEqual(task?.dueDate, due, text)
            XCTAssertEqual(task?.dueTimeIncluded, true, text)
        }
    }

    func testReminder_InDoubtTheOldWay() {
        for text in ["erinner mich nicht mehr an den zahnarzt", "erinner mich jeden morgen um 8 an die tabletten",
                     "erinner mich morgen an die miete", "erinner mich morgen gegen 9 an den anruf", "wann erinnerst du mich?",
                     "erinner mich um halb 10 an den anruf", "erinner mich morgen oder übermorgen um 9 an den anruf",
                     "erinner mich um 9 an den anruf", // already past at 17:10
                     "erinner mich morgen um 9 und um 12 an den anruf", "erinner mich morgen um 9", "erinner mich morgen um 9 daran"] {
            XCTAssertNil(ReminderTalk.read(text, now: now), text)
        }
    }
}
