import XCTest
import SwiftData
@testable import DONNA

/// Tasks in the day's overview by name, and tasks with time left („diese Woche“, „bis …“).
@MainActor
final class TaskWindowTests: XCTestCase {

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
    }

    private func day(_ n: Int, _ hour: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: n, to: Date())!)!
    }
    private func tasks() -> [DONNATask] { (try? context.fetch(FetchDescriptor<DONNATask>())) ?? [] }
    private func sentence(_ n: Int, events: [CalendarEvent] = []) -> String {
        DayOverview.sentence(of: day(n), label: "Heute", events: events, occurrences: [], tasks: tasks())
    }

    func testOverviewNamesTheTasksOfTheDayTimedFirst() {
        _ = handler.execute(.createTask(title: "Paket", dueDate: day(3), priority: .none))
        _ = handler.execute(.createTask(title: "Folien", dueDate: day(3, 18), priority: .high, dueTimeIncluded: true))
        XCTAssertEqual(sentence(3), "Heute steht nichts Festes an. Zu erledigen: Folien um 18:00 und Paket.")
    }

    func testManyTasksAreCountedWithTheFirstNamed() {
        for t in ["A", "B", "C", "D"] { _ = handler.execute(.createTask(title: t, dueDate: day(3), priority: .none)) }
        XCTAssertTrue(sentence(3).hasSuffix("4 Aufgaben sind fällig, zuerst A."), sentence(3))
    }

    func testWindowTaskIsSuggestedOnceOnTheCalmestDay() {
        _ = handler.execute(.createTask(title: "Steuer", dueDate: day(6), priority: .none, dueTimeIncluded: true, windowStart: day(3)))
        let task = tasks()[0]
        XCTAssertFalse(task.dueTimeIncluded)
        XCTAssertTrue(task.isWindow)
        // Day 3 is full, day 4 is free.
        let busy = CalendarEvent(title: "Uni", startTime: day(3, 9), endTime: day(3, 17))
        context.insert(busy)
        XCTAssertFalse(sentence(3, events: [busy]).contains("Steuer"))
        XCTAssertTrue(sentence(4, events: [busy]).contains("Heute passt gut für Steuer, Zeit ist bis "), sentence(4, events: [busy]))
        XCTAssertFalse(sentence(5, events: [busy]).contains("Steuer"))
        // On the last day it is simply due.
        XCTAssertTrue(sentence(6, events: [busy]).contains("Zu erledigen: Steuer."))
    }

    func testWeeksRunToSunday() {
        let wednesday = cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 10))!
        let this = TaskWindow.thisWeek(from: wednesday), next = TaskWindow.nextWeek(from: wednesday)
        XCTAssertEqual(cal.component(.day, from: this.start), 23)
        XCTAssertEqual(cal.component(.day, from: this.end), 27)
        XCTAssertEqual(cal.component(.day, from: next.start), 28)
        XCTAssertEqual(cal.component(.day, from: next.end), 3)
    }

    func testChatUntilNeedsADayInTheFuture() {
        XCTAssertNil(InteractionOrchestrator.taskWindow("until", until: day(-1)))
        XCTAssertNil(InteractionOrchestrator.taskWindow(nil, until: day(2)))
        let w = InteractionOrchestrator.taskWindow("until", until: day(7))
        XCTAssertEqual(w?.start, cal.startOfDay(for: .now))
        XCTAssertEqual(w?.end, cal.startOfDay(for: day(7)))
    }

    func testWindowSurvivesUndoOfAnEdit() {
        _ = handler.execute(.createTask(title: "Steuer", dueDate: cal.startOfDay(for: day(6)), priority: .none, windowStart: cal.startOfDay(for: day(1))))
        var changes = TaskChanges()
        changes.windowStart = .clear
        _ = handler.execute(.updateTask(id: tasks()[0].id, changes: changes))
        XCTAssertNil(tasks()[0].windowStart)
        try? DONNAUndoManager.shared.undo(context: context)
        XCTAssertEqual(tasks()[0].windowStart, cal.startOfDay(for: day(1)))
    }

    /// The detail screen of a deleted routine must not read its fields any more (alpha crash).
    func testDeletedRoutineIsGone() {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Sport", frequency: .daily, preferredTimeOfDay: day(0, 17), durationMinutes: 45, category: .sport)))
        let routine = ((try? context.fetch(FetchDescriptor<Routine>())) ?? [])[0]
        XCTAssertFalse(routine.isGone)
        _ = handler.execute(.deleteRoutine(id: routine.id))
        XCTAssertTrue(routine.isGone)
    }
}
