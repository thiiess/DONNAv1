import XCTest
import SwiftData
@testable import DONNA

/// Editing and regenerating in the chat, tasks that wait for others, night colours, Siri.
@MainActor
final class ChatToolsAndTasksTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var handler: CommandHandler { CommandHandler(modelContext: context) }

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

    private func messages() -> [ChatMessage] {
        ((try? context.fetch(FetchDescriptor<ChatMessage>())) ?? []).sorted { $0.timestamp < $1.timestamp }
    }
    private func tasks() -> [DONNATask] { (try? context.fetch(FetchDescriptor<DONNATask>())) ?? [] }
    private func task(_ title: String) -> DONNATask { tasks().first { $0.title == title }! }

    func testOnlyTheLastUnconfirmedExchangeCanBeTakenBack() {
        let o = InteractionOrchestrator(modelContext: context)
        XCTAssertNil(o.retractable(in: messages()))
        _ = handler.execute(.postUserMessage(content: "Wie lerne ich besser?"))
        _ = handler.execute(.postAssistantMessage(content: "Mit Pausen.", outputType: .interpretation))
        XCTAssertEqual(o.retractable(in: messages())?.canRegenerate, true)
        // Carried out and confirmed: taking the question back would hide what happened.
        _ = handler.execute(.postAssistantMessage(content: "Eingetragen.", outputType: .interpretation))
        XCTAssertNil(o.retractable(in: messages()))
    }

    func testLocalAnswersAreNotRegenerated() {
        let o = InteractionOrchestrator(modelContext: context)
        _ = handler.execute(.postUserMessage(content: "Was steht heute an?"))
        _ = handler.execute(.postAssistantMessage(content: "Nichts.", outputType: .interpretation, isLocalOnly: true))
        XCTAssertEqual(o.retractable(in: messages())?.canRegenerate, false)
    }

    func testDeletingFromAMessageKeepsWhatWasBefore() {
        for text in ["eins", "zwei", "drei"] { _ = handler.execute(.postUserMessage(content: text)) }
        _ = handler.execute(.deleteMessages(from: messages()[1].id))
        XCTAssertEqual(messages().map(\.content), ["eins"])
    }

    func testTaskWaitsUntilTheOtherIsDoneAndOnlyOneLevel() {
        _ = handler.execute(.createTask(title: "Recherche", dueDate: nil, priority: .none))
        _ = handler.execute(.createTask(title: "Hausarbeit", dueDate: nil, priority: .none, blockedBy: task("Recherche").id))
        _ = handler.execute(.createTask(title: "Abgabe", dueDate: nil, priority: .none))
        XCTAssertEqual(task("Hausarbeit").blocker(in: tasks())?.title, "Recherche")
        // Abgabe → Hausarbeit → Recherche would be two levels; Recherche → anything too.
        var changes = TaskChanges()
        changes.blockedBy = .set(task("Hausarbeit").id)
        guard case .failure = handler.execute(.updateTask(id: task("Abgabe").id, changes: changes)) else { return XCTFail() }
        XCTAssertTrue(DONNATask.possibleBlockers(for: task("Recherche").id, in: tasks()).isEmpty)

        _ = handler.execute(.completeTask(id: task("Recherche").id))
        XCTAssertNil(task("Hausarbeit").blocker(in: tasks()))
        _ = handler.execute(.undo)
        XCTAssertNotNil(task("Hausarbeit").blocker(in: tasks()))
    }

    func testBlockerSurvivesDeleteAndUndo() {
        _ = handler.execute(.createTask(title: "A", dueDate: nil, priority: .none))
        _ = handler.execute(.createTask(title: "B", dueDate: nil, priority: .none, blockedBy: task("A").id))
        _ = handler.execute(.deleteTask(id: task("B").id))
        _ = handler.execute(.undo)
        XCTAssertEqual(task("B").blocker(in: tasks())?.title, "A")
    }

    func testNight() {
        let cal = Calendar.current
        func at(_ h: Int) -> Date { cal.date(bySettingHour: h, minute: 30, second: 0, of: Date())! }
        XCTAssertTrue(NightDimming.isNight(at(22), window: nil))
        XCTAssertFalse(NightDimming.isNight(at(21), window: nil))
        let window = SleepWindow(date: Date(), bedtime: at(20), wakeTime: at(7))
        XCTAssertTrue(NightDimming.isNight(at(21), window: window))
        XCTAssertFalse(NightDimming.isNight(at(12), window: window))
    }

    func testSiriAnswers() {
        XCTAssertEqual(AddTaskIntent.run(" Milch ", in: context), "„Milch“ steht auf der Liste.")
        XCTAssertEqual(tasks().map(\.title), ["Milch"])
        XCTAssertTrue(RecoveryIntent.run(in: context).hasPrefix("Heute ist ein Erholungstag."))
    }

    func testDailyQuotaIsRememberedUntilItStartsAgain() {
        let defaults = UserDefaults(suiteName: "QuotaTests")!
        defaults.removePersistentDomain(forName: "QuotaTests")
        XCTAssertTrue(GeminiQuota.isDailyLimit(.apiError(429, "Generate content requests per day limit exceeded on Free Tier")))
        XCTAssertFalse(GeminiQuota.isDailyLimit(.apiError(429, "requests per minute")))
        XCTAssertFalse(GeminiQuota.isDailyLimit(.apiError(503, "per day")))
        let now = Date()
        GeminiQuota.markUsedUp("a", now: now, defaults: defaults)
        XCTAssertTrue(GeminiQuota.isUsedUp("a", now: now, defaults: defaults))
        XCTAssertFalse(GeminiQuota.isUsedUp("b", now: now, defaults: defaults))
        XCTAssertFalse(GeminiQuota.isUsedUp("a", now: now.addingTimeInterval(25 * 3600), defaults: defaults))
    }

    func testShorterInTheEvening() {
        XCTAssertEqual(InternalAssistantClient.toneNote(hour: 12), "")
        XCTAssertTrue(InternalAssistantClient.toneNote(hour: 19).contains("Abend"))
        XCTAssertTrue(InternalAssistantClient.toneNote(hour: 2).contains("Nacht"))
    }
}
