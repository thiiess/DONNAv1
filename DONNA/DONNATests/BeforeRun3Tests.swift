import XCTest
import SwiftData
@testable import DONNA

// Fixes after simulated user test run 2 (docs/usertests/run-2.md), before run 3.
// Progress and results: docs/usertests/before-run-3.md.
//
// Every test runs on a fixed clock (today at 17:10), for the chat and for CommandHandler, so it
// passes at any time of day. No test reaches Gemini: the app's gate (R1-22) stops every request,
// and `toModel` counts what would have gone there.

@MainActor
final class BeforeRun3Tests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    static let fixedNow = Calendar.current.date(bySettingHour: 17, minute: 10, second: 0, of: Date())!
    private var now: Date { Self.fixedNow }
    private var handler: CommandHandler { CommandHandler(modelContext: context, now: { Self.fixedNow }) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func chat(at time: Date? = nil) -> InteractionOrchestrator {
        let t = time ?? Self.fixedNow
        return InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { t })
    }
    /// Today + n days at the given time, on the fixed clock.
    private func at(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: now)!)!
    }
    private func sleep23to7() { _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7))) }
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

    // MARK: - Phase 1: a clock for the chat

    func testClock_DefaultIsTheRealClock() {
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        XCTAssertLessThan(abs(chat.now().timeIntervalSinceNow), 2)
    }

    func testClock_ChatAndHandlerUseTheInjectedTime() async {
        // Three days ahead at 10:00: „morgen" is the fourth day, whatever the real clock says.
        let later = at(3, 10)
        let chat = chat(at: later)
        await chat.process(userInput: "zahnarzt morgen 9 uhr")
        XCTAssertEqual(chat.phase, .awaitingConsent)
        chat.confirm()
        let event = all(CalendarEvent.self).first
        XCTAssertEqual(event.map { cal.startOfDay(for: $0.startTime) }, cal.startOfDay(for: at(4, 0)))
    }

    /// R1-06 / R2-10: a learning block of today that has begun (or begins soon) can still be moved on the device.
    private func learning(startingAt start: Date, minutes: Int = 240) {
        sleep23to7()
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: start, durationMinutes: minutes, category: .learning, startDate: at(0, 0))))
        DONNAUndoManager.shared.clear()
    }

    func testR2_10_BegunBlockKeepsItsEntryToday() {
        learning(startingAt: now.addingTimeInterval(-3 * 3600))
        XCTAssertTrue(all(RoutineOccurrence.self).contains { cal.isDate($0.scheduledDate, inSameDayAs: now) }, "a running block keeps today's entry")
    }

    func testR2_10_BlockThatIsOverStartsTomorrow() {
        learning(startingAt: now.addingTimeInterval(-3 * 3600), minutes: 60)
        XCTAssertFalse(all(RoutineOccurrence.self).contains { cal.isDate($0.scheduledDate, inSameDayAs: now) }, "unchanged: a block that is over starts tomorrow")
    }

    func testR2_10_BegunOrSoonBlockIsMovedOnTheDevice() async {
        for start in [now.addingTimeInterval(-3 * 3600), now.addingTimeInterval(10 * 60)] {
            for text in ["verschieb das lernen von heute auf morgen", "das lernen heute bitte auf morgen verlegen", "das lernen bitte auf morgen verschieben",
                         "verschieb das lernen auf morgen"] {
                setUpFresh()
                learning(startingAt: start)
                let before = toModel
                let chat = chat()
                await chat.process(userInput: text)
                XCTAssertEqual(toModel, before, "went to the model: \(text)")
                XCTAssertEqual(chat.phase, .awaitingConsent, text)
                XCTAssertTrue(chat.currentProposal?.contains("Lernen") == true, chat.currentProposal ?? text)
            }
        }
    }

    func testR2_10_SentencesThatMoveNothing() async {
        learning(startingAt: now.addingTimeInterval(-3 * 3600))
        for text in ["lernen war heute echt zäh", "wann ist morgen lernen?", "ich hab heute nicht gelernt"] {
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertNotEqual(chat.phase, .awaitingConsent, text)
        }
    }

    func testR2_10_BlockThatIsOverIsSaidOnTheDevice() async {
        learning(startingAt: now.addingTimeInterval(-3 * 3600), minutes: 60)
        let before = toModel
        let chat = chat()
        await chat.process(userInput: "verschieb das lernen von heute auf morgen")
        XCTAssertEqual(toModel, before, "went to the model")
        XCTAssertNotEqual(chat.phase, .awaitingConsent)
        XCTAssertTrue(chat.lastAssistantMessage?.contains("nichts zu verschieben") == true, chat.lastAssistantMessage ?? "")
    }

    func testR1_06_DochNichtAfterMovingABegunBlock() async {
        learning(startingAt: now.addingTimeInterval(-10 * 60), minutes: 120)
        let chat = chat()
        await chat.process(userInput: "verschieb das lernen auf morgen")
        chat.confirm()
        let before = toModel
        await chat.process(userInput: "doch nicht")
        XCTAssertEqual(toModel, before)
        XCTAssertEqual(chat.phase, .awaitingConsent)
    }

    // MARK: - Helpers

    /// A new empty database inside one test.
    private func setUpFresh() {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try! ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
    }
}
