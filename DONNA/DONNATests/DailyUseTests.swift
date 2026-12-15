import XCTest
import SwiftData
@testable import DONNA

/// What a normal day needs: entering, changing and settling tasks and routines.
@MainActor
final class DailyUseTests: XCTestCase {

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

    private func at(_ day: Int, _ hour: Int) -> Date {
        cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
    }
    private func tasks() -> [DONNATask] { (try? context.fetch(FetchDescriptor<DONNATask>())) ?? [] }
    private func routine() -> Routine { ((try? context.fetch(FetchDescriptor<Routine>())) ?? [])[0] }
    private func planned() -> [RoutineOccurrence] {
        ((try? context.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).filter { $0.status == .scheduled }.sorted { $0.scheduledDate < $1.scheduledDate }
    }
    private func plan(_ s: NotificationSettings = .init()) -> [PlannedNotification] {
        NotificationPlanner.plan(modelContext: context, settings: s)
    }

    // MARK: Tasks

    func testTaskWithTimeGetsReminderThirtyMinutesBefore() {
        _ = handler.execute(.createTask(title: "Anrufen", dueDate: at(1, 15), priority: .none, dueTimeIncluded: true))
        XCTAssertEqual(plan().first?.date, at(1, 15).addingTimeInterval(-1800))
        XCTAssertEqual(plan().first?.taskID, tasks()[0].id)
    }

    func testTaskWithoutTimeRemindsInTheMorningUnlessBriefingDoes() {
        _ = handler.execute(.createTask(title: "Müll", dueDate: cal.startOfDay(for: at(2, 0)), priority: .none))
        XCTAssertEqual(plan().first?.date, at(2, 9))
        let briefing = NotificationSettings(morning: DateComponents(hour: 7, minute: 30))
        XCTAssertNil(plan(briefing).first { $0.taskID != nil })
    }

    func testDoneTaskCanBeReopened() {
        _ = handler.execute(.createTask(title: "A", dueDate: nil, priority: .none))
        _ = handler.execute(.completeTask(id: tasks()[0].id))
        _ = handler.execute(.reopenTask(id: tasks()[0].id))
        XCTAssertEqual(tasks()[0].status, .open)
        XCTAssertNil(tasks()[0].completedAt)
    }

    func testRemovingTheDateAlsoRemovesTheTime() {
        _ = handler.execute(.createTask(title: "A", dueDate: at(1, 15), priority: .none, dueTimeIncluded: true))
        _ = handler.execute(.updateTask(id: tasks()[0].id, changes: TaskChanges(dueDate: .clear)))
        XCTAssertFalse(tasks()[0].dueTimeIncluded)
    }

    // MARK: Routines

    func testChosenWeekdaysOnly() {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Gym", frequency: .custom, preferredTimeOfDay: at(0, 23), durationMinutes: 30, weekdays: [2, 5])))
        XCTAssertFalse(planned().isEmpty)
        XCTAssertEqual(Set(planned().map { cal.component(.weekday, from: $0.scheduledDate) }), [2, 5])
        XCTAssertEqual(routine().frequencyLabel, "Mo, Do")
    }

    func testChangingWeekdaysReplansAndUndoRestores() {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Gym", frequency: .custom, preferredTimeOfDay: at(0, 23), durationMinutes: 30, weekdays: [2])))
        let r = routine()
        _ = handler.execute(.updateRoutine(id: r.id, title: "Gym", frequency: .custom, preferredTimeOfDay: r.preferredTimeOfDay, durationMinutes: 45, category: .sport, weekdays: [3, 6]))
        XCTAssertEqual(Set(planned().map { cal.component(.weekday, from: $0.scheduledDate) }), [3, 6])
        XCTAssertEqual(r.durationMinutes, 45)
        _ = handler.execute(.undo)
        try? context.save()
        XCTAssertEqual(Set(planned().map { cal.component(.weekday, from: $0.scheduledDate) }), [2])
        XCTAssertEqual(r.weekdays, [2])
    }

    func testPausedRoutineIsQuietAndComesBack() {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Lesen", frequency: .daily, preferredTimeOfDay: at(0, 23), durationMinutes: 30)))
        let count = planned().count
        _ = handler.execute(.setRoutineActive(id: routine().id, active: false))
        XCTAssertTrue(planned().isEmpty)
        XCTAssertTrue(plan().isEmpty)
        _ = handler.execute(.setRoutineActive(id: routine().id, active: true))
        XCTAssertEqual(planned().count, count)
    }

    func testPassedTimeTodayIsNotPlannedAsMissed() {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Früh", frequency: .daily, preferredTimeOfDay: cal.startOfDay(for: Date()), durationMinutes: 5)))
        XCTAssertTrue(planned().allSatisfy { $0.scheduledDate > Date() })
    }

    func testReopenAndOneHourLaterStayOpen() {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Sport", frequency: .daily, preferredTimeOfDay: at(0, 20), durationMinutes: 30)))
        let occ = planned().last!
        _ = handler.execute(.completeOccurrence(id: occ.id))
        _ = handler.execute(.reopenOccurrence(id: occ.id))
        XCTAssertEqual(occ.status, .scheduled)
        let later = occ.scheduledDate.addingTimeInterval(3600)
        _ = handler.execute(.rescheduleOccurrence(id: occ.id, newDate: later))
        XCTAssertEqual(occ.status, .scheduled)
        XCTAssertEqual(occ.scheduledDate, later)
    }

    func testSuggestedTimesAreNeverAtNight() {
        let midnight = cal.date(bySettingHour: 0, minute: 13, second: 0, of: at(0, 0))!
        XCTAssertEqual(Date.suggestedStart(on: midnight, now: midnight), at(0, 9))
        XCTAssertEqual(Date.suggestedStart(on: at(0, 14), now: at(0, 14)), at(0, 15))
        XCTAssertEqual(Date.suggestedStart(on: at(1, 0), now: midnight), at(1, 10))
    }
}
