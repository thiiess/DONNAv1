import XCTest
import SwiftData
@testable import DONNA

// Fixes after simulated user test run 1 (docs/usertests/run-1.md), before run 2.
// Progress and results: docs/usertests/before-run-2.md.

@MainActor
final class BeforeRun2Tests: XCTestCase {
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

    // MARK: - Phase 1: R1-22, no test reaches Gemini without DONNA_EVAL

    func testR1_22_GateStopsEveryModelRequestInTests() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["DONNA_EVAL"] != nil, "eval run: the gate is meant to be open")
        XCTAssertFalse(ModelNetworkGate.isOpen)
        let before = ModelNetworkGate.blocked
        do {
            _ = try await GeminiModel().answer(ModelRequest(system: "-", user: "-", schema: [:]))
            XCTFail("a request left the app")
        } catch AssistantError.apiError(let code, _) {
            XCTAssertEqual(code, 400)
        }
        do {
            _ = try await ExternalResearchClient().research(query: "-")
            XCTFail("a research request left the app")
        } catch AssistantError.apiError(let code, _) {
            XCTAssertEqual(code, 400)
        }
        XCTAssertEqual(ModelNetworkGate.blocked, before + 2)
    }

    func testR1_22_ChatStillAnswersWhenTheModelIsBlocked() async throws {
        try XCTSkipIf(ModelNetworkGate.isOpen)
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        let before = ModelNetworkGate.blocked
        await chat.process(userInput: "erzähl mir was über das wetter auf dem mars")
        XCTAssertGreaterThan(ModelNetworkGate.blocked, before, "a free sentence goes to the model, and the gate must stop it")
        XCTAssertNotEqual(chat.phase, .awaitingConsent)
    }
}
