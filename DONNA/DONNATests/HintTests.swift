import XCTest
import SwiftData
@testable import DONNA

/// DONNA's own messages: which rule speaks up, and what the buttons do.
@MainActor
final class HintTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!
    private var defaults: UserDefaults!
    private var handler: CommandHandler { CommandHandler(modelContext: context) }
    private let cal = Calendar.current
    /// Wednesday, 10:00 in a week far enough ahead that nothing depends on today.
    private var now: Date { cal.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: 10))! }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        defaults = UserDefaults(suiteName: "HintTests")!
        defaults.removePersistentDomain(forName: "HintTests")
        DONNAUndoManager.shared.clear()
        AppRouter.shared.subject = nil
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: day, to: now)!)!
    }
    private func event(_ title: String, _ day: Int, _ from: Int, _ to: Int) {
        context.insert(CalendarEvent(title: title, startTime: at(day, from), endTime: at(day, to)))
    }
    private func hints() -> [Hint] { DayAdvisor.hints(modelContext: context, now: now) }
    private func messages() -> [ChatMessage] {
        ((try? context.fetch(FetchDescriptor<ChatMessage>())) ?? []).sorted { $0.timestamp < $1.timestamp }
    }

    // MARK: Rules

    func testQuietWhenThePlanIsFine() {
        event("Seminar", 0, 10, 12)
        event("Fußball", 0, 18, 20)
        XCTAssertTrue(hints().isEmpty, hints().map(\.text).joined())
    }

    func testSportRightAfterSimilarSport() {
        event("Fußball", -1, 18, 20)
        event("Beintraining", 0, 17, 18)
        XCTAssertEqual(hints().map(\.kind), [.sport])
    }

    func testTheSameDailyHabitIsNeverCriticised() {
        for day in -2..<7 { event("Joggen", day, 7, 8) }
        XCTAssertTrue(hints().isEmpty)
    }

    func testLongLearningAndFullDay() {
        event("Lernen", 0, 9, 13)
        // Breaks are drawn into the block, no message for them.
        XCTAssertEqual(hints().map(\.kind), [])
        event("Arbeit", 0, 13, 20)
        XCTAssertEqual(hints().first?.kind, .load)
    }

    func testFourEveningsInTheWeek() {
        for day in -2...1 { event("Treffen \(day)", day, 19, 21) }
        XCTAssertEqual(hints().map(\.kind), [.load])
    }

    func testWordsAreNotFoundInsideOtherWords() {
        XCTAssertEqual(DayAdvisor.category(of: "Kartoffelauflauf mit Kollegen"), .custom)
        XCTAssertEqual(DayAdvisor.category(of: "Kennenlernen Team"), .custom)
        XCTAssertEqual(DayAdvisor.category(of: "Fußballtraining"), .sport)
        XCTAssertEqual(DayAdvisor.category(of: "Lernblock Statistik"), .learning)
    }

    // MARK: Conflicts

    func testWaysOutOfAConflictAreFreeTimes() {
        event("A", 0, 12, 14)
        event("B", 0, 13, 14)
        event("C", 0, 14, 15)
        try? context.save()
        let all = ((try? context.fetch(FetchDescriptor<CalendarEvent>())) ?? []).sorted { $0.startTime < $1.startTime }
        // B cannot follow A because C is there; A (two hours) fits in before B at 11.
        let ways = ProactiveMonitor.waysOut(of: all[0], all[1], events: all, now: at(0, 8))
        XCTAssertEqual(ways.map(\.label), ["„A“ auf 11:00"])
    }

    // MARK: Buttons

    private func post(_ kind: HintKind, _ actions: [HintAction]) -> ChatMessage {
        _ = handler.execute(.postAssistantMessage(content: "?", outputType: .proposal, isLocalOnly: true,
                                                  actionsJSON: HintPayload(kind: kind, actions: actions).json))
        return messages().last!
    }

    func testButtonRunsItsCommandOnceAndCanBeUndone() {
        _ = handler.execute(.createTask(title: "Steuer", dueDate: nil, priority: .none))
        let task = (try? context.fetch(FetchDescriptor<DONNATask>()))!.first!
        let action = HintAction.command("Löschen", ["type": "deleteTask", "taskID": task.id.uuidString])
        let message = post(.someday, [action])
        let o = InteractionOrchestrator(modelContext: context)
        XCTAssertNil(o.perform(action, on: message, defaults: defaults))
        XCTAssertEqual((try? context.fetchCount(FetchDescriptor<DONNATask>())), 0)
        XCTAssertNil(message.actionsJSON)
        XCTAssertTrue(messages().last!.isLocalOnly)
        _ = handler.execute(.undo)
        XCTAssertEqual((try? context.fetchCount(FetchDescriptor<DONNATask>())), 1)
    }

    func testThreeRejectionsOfferToStopAndStoppingWorks() {
        let o = InteractionOrchestrator(modelContext: context)
        for _ in 0..<3 {
            let action = HintAction.reject("So lassen")
            _ = o.perform(action, on: post(.sport, [action]), defaults: defaults)
        }
        let question = messages().last { $0.actionsJSON != nil }!
        XCTAssertTrue(question.content.contains("weglassen"), question.content)
        XCTAssertTrue(HintKind.sport.isWanted(modelContext: context, defaults: defaults))
        _ = o.perform(HintPayload(message: question)!.actions[0], on: question, defaults: defaults)
        XCTAssertFalse(HintKind.sport.isWanted(modelContext: context, defaults: defaults))
        XCTAssertTrue(HintKind.load.isWanted(modelContext: context, defaults: defaults))
    }

    func testSettingSwitchesAKindOff() {
        defaults.set(false, forKey: "donna_science_general")
        XCTAssertFalse(HintKind.load.isWanted(modelContext: context, defaults: defaults))
    }

    // MARK: Focus time

    func testFocusTimeIsLearnedFromCompletedTasks() {
        XCTAssertEqual(FocusTime.startHour(modelContext: context, now: now), 10)
        _ = handler.execute(.setExplicitPreference(key: "productive_hours_start", value: "18"))
        XCTAssertEqual(FocusTime.startHour(modelContext: context, now: now), 18)
        for n in 1...20 {
            let task = DONNATask(title: "T\(n)", status: .completed)
            task.completedAt = at(-n, n % 4 == 0 ? 20 : 8)
            context.insert(task)
        }
        XCTAssertEqual(FocusTime.learned(modelContext: context, now: now).map { (6...8).contains($0) }, true)
    }
}
