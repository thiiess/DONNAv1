import XCTest
import SwiftData
@testable import DONNA

// A1 before run 3: „Erledigt", „In 1 Stunde" and „Morgen" on task reminders.
// Fixed clock; snoozes live in their own UserDefaults suite, never in the app's.

@MainActor
final class TaskLaterTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var defaults: UserDefaults!
    private var suite: String!
    private let cal = Calendar.current
    private let now = Calendar.current.date(bySettingHour: 17, minute: 10, second: 0, of: Date())!
    private var handler: CommandHandler { CommandHandler(modelContext: context, now: { [now] in now }) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func at(_ offset: Int, _ hour: Int, _ minute: Int = 0, from base: Date? = nil) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: base ?? now)!)!
    }
    private func settings() -> NotificationSettings {
        var s = NotificationSettings(morning: nil, evening: nil, followUps: false)
        s.taskSnoozes = TaskLater.snoozes(defaults: defaults)
        return s
    }
    private func plan(at time: Date? = nil) -> [PlannedNotification] {
        NotificationPlanner.plan(modelContext: context, settings: settings(), now: time ?? now).filter { $0.taskID != nil }
    }
    private func task(_ title: String, due: Date?, time: Bool = true) -> DONNATask {
        _ = handler.execute(.createTask(title: title, dueDate: due, priority: .none, dueTimeIncluded: time))
        return all(DONNATask.self).first { $0.title == title }!
    }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        suite = "TaskLaterTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        DONNAUndoManager.shared.clear()
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: In 1 Stunde

    func testLater_RemindsOnceInAnHourAndDoesNotChangeTheTask() {
        let t = task("Steuer", due: at(0, 18, 30))
        XCTAssertEqual(plan().map(\.id), ["task_reminder_\(t.id.uuidString)"])
        let fire = TaskLater.remindAgain(taskID: t.id, modelContext: context, now: now, defaults: defaults)
        XCTAssertEqual(fire, now.addingTimeInterval(3600))
        let after = plan()
        XCTAssertEqual(after.map(\.id), ["task_later_\(t.id.uuidString)"], "never two reminders for one task")
        XCTAssertEqual(after.first?.date, now.addingTimeInterval(3600))
        XCTAssertEqual(t.dueDate, at(0, 18, 30), "the task stays as it is")
        XCTAssertEqual(t.status, .open)
    }

    func testLater_TappedTwiceIsStillOneReminder() {
        let t = task("Steuer", due: at(0, 17, 30))
        TaskLater.remindAgain(taskID: t.id, modelContext: context, now: now, defaults: defaults)
        TaskLater.remindAgain(taskID: t.id, modelContext: context, now: now.addingTimeInterval(3700), defaults: defaults)
        let p = plan(at: now.addingTimeInterval(3700))
        XCTAssertEqual(p.count, 1)
        XCTAssertEqual(p.first?.date, now.addingTimeInterval(7300))
    }

    func testLater_SurvivesEveryReplan() {
        // rescheduleAll builds the plan again from the stored settings after every change.
        let t = task("Steuer", due: at(0, 17, 30))
        TaskLater.remindAgain(taskID: t.id, modelContext: context, now: now, defaults: defaults)
        _ = handler.execute(.createTask(title: "Anderes", dueDate: nil, priority: .none))
        for _ in 0..<3 {
            let fresh = NotificationPlanner.plan(modelContext: context, settings: NotificationSettings(defaults: defaults), now: now)
            XCTAssertEqual(fresh.filter { $0.taskID == t.id }.map(\.id), ["task_later_\(t.id.uuidString)"])
        }
    }

    func testLater_LapsesWhenTheTaskIsDoneMovedOrDeleted() {
        let done = task("Erledigt", due: at(0, 17, 30))
        let moved = task("Verschoben", due: at(0, 17, 30))
        let gone = task("Gelöscht", due: at(0, 17, 30))
        for t in [done, moved, gone] { TaskLater.remindAgain(taskID: t.id, modelContext: context, now: now, defaults: defaults) }
        _ = handler.execute(.completeTask(id: done.id))
        TaskLater.moveToTomorrow(taskID: moved.id, modelContext: context, now: now)
        let goneID = gone.id
        _ = handler.execute(.deleteTask(id: goneID))
        let p = plan()
        XCTAssertFalse(p.contains { $0.taskID == done.id })
        XCTAssertFalse(p.contains { $0.taskID == goneID })
        XCTAssertEqual(p.filter { $0.taskID == moved.id }.map(\.id), ["task_reminder_\(moved.id.uuidString)"], "moved: the usual reminder for tomorrow")
        XCTAssertEqual(p.first { $0.taskID == moved.id }?.date, at(1, 17, 0))
    }

    func testLater_NeverInsideTheSleepWindow() {
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7)))
        let t = task("Steuer", due: at(0, 22, 0))
        let late = at(0, 22, 15)
        let fire = TaskLater.remindAgain(taskID: t.id, modelContext: context, now: late, defaults: defaults)
        XCTAssertEqual(fire, at(1, 7, 0), "23:15 is sleep: when the user wakes up")
        XCTAssertEqual(plan(at: late).first?.date, at(1, 7, 0))
        // Right before bedtime it still fits.
        XCTAssertEqual(TaskLater.remindAgain(taskID: t.id, modelContext: context, now: at(0, 21, 59), defaults: defaults), at(0, 22, 59))
        // After midnight, inside the window: same morning.
        XCTAssertEqual(TaskLater.outsideSleep(at(1, 2, 30), window: all(SleepWindow.self).first), at(1, 7, 0))
    }

    func testLater_DayWindowForNightWorkers() {
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 7), wakeTime: at(0, 14)))
        XCTAssertEqual(TaskLater.outsideSleep(at(0, 7, 30), window: all(SleepWindow.self).first), at(0, 14, 0))
        XCTAssertEqual(TaskLater.outsideSleep(at(0, 20, 0), window: all(SleepWindow.self).first), at(0, 20, 0))
    }

    func testLater_TaskDoneOrDeletedBeforeTheTap() {
        let done = task("Erledigt", due: at(0, 17, 30))
        _ = handler.execute(.completeTask(id: done.id))
        NotificationActionHandler.applyTask(action: TaskLater.laterAction, taskID: done.id, modelContext: context, now: now, defaults: defaults)
        XCTAssertTrue(TaskLater.snoozes(defaults: defaults).isEmpty)
        let gone = task("Gelöscht", due: at(0, 17, 30))
        let id = gone.id
        _ = handler.execute(.deleteTask(id: id))
        NotificationActionHandler.applyTask(action: TaskLater.laterAction, taskID: id, modelContext: context, now: now, defaults: defaults)
        NotificationActionHandler.applyTask(action: TaskLater.tomorrowAction, taskID: id, modelContext: context, now: now, defaults: defaults)
        NotificationActionHandler.applyTask(action: NotificationActionHandler.doneAction, taskID: id, modelContext: context, now: now, defaults: defaults)
        XCTAssertTrue(TaskLater.snoozes(defaults: defaults).isEmpty)
        XCTAssertEqual(all(DONNATask.self).count, 1)
        // „Morgen" on a done task leaves it where it was.
        NotificationActionHandler.applyTask(action: TaskLater.tomorrowAction, taskID: done.id, modelContext: context, now: now, defaults: defaults)
        XCTAssertEqual(done.dueDate, at(0, 17, 30))
        XCTAssertEqual(done.status, .completed)
    }

    func testLater_WorksForTasksWithoutATime() {
        let t = task("Wäsche", due: cal.startOfDay(for: now), time: false)
        TaskLater.remindAgain(taskID: t.id, modelContext: context, now: now, defaults: defaults)
        XCTAssertEqual(plan().map(\.id), ["task_later_\(t.id.uuidString)"])
    }

    // MARK: Morgen

    func testTomorrow_KeepsTheTimeAndCanBeUndone() {
        let t = task("Steuer", due: at(0, 17, 30))
        NotificationActionHandler.applyTask(action: TaskLater.tomorrowAction, taskID: t.id, modelContext: context, now: now, defaults: defaults)
        XCTAssertEqual(t.dueDate, at(1, 17, 30))
        XCTAssertTrue(t.dueTimeIncluded)
        _ = handler.execute(.undo)
        XCTAssertEqual(t.dueDate, at(0, 17, 30))
    }

    func testTomorrow_FromAnOldDayGoesToTomorrowNotTheDayAfterTheOldOne() {
        let t = task("Miete", due: at(-5, 9, 0))
        TaskLater.moveToTomorrow(taskID: t.id, modelContext: context, now: now)
        XCTAssertEqual(t.dueDate, at(1, 9, 0))
    }

    func testTomorrow_EndOfMonthAndYear() {
        let jan31 = cal.date(from: DateComponents(year: 2027, month: 1, day: 31, hour: 20))!
        let t = task("Steuer", due: cal.date(from: DateComponents(year: 2027, month: 1, day: 31, hour: 21, minute: 15))!)
        TaskLater.moveToTomorrow(taskID: t.id, modelContext: context, now: jan31)
        XCTAssertEqual(t.dueDate, cal.date(from: DateComponents(year: 2027, month: 2, day: 1, hour: 21, minute: 15)))
        let dec31 = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 10))!
        let u = task("Silvester", due: cal.startOfDay(for: dec31), time: false)
        TaskLater.moveToTomorrow(taskID: u.id, modelContext: context, now: dec31)
        XCTAssertEqual(u.dueDate, cal.date(from: DateComponents(year: 2027, month: 1, day: 1)))
        XCTAssertFalse(u.dueTimeIncluded)
    }

    func testTomorrow_TaskWithASpanBecomesTomorrowAndUndoBringsTheSpanBack() {
        _ = handler.execute(.createTask(title: "Fenster putzen", dueDate: at(3, 0, 0), priority: .none, windowStart: cal.startOfDay(for: now)))
        let t = all(DONNATask.self).first!
        XCTAssertTrue(t.isWindow)
        TaskLater.moveToTomorrow(taskID: t.id, modelContext: context, now: now)
        XCTAssertEqual(t.dueDate, cal.startOfDay(for: at(1, 0)))
        XCTAssertNil(t.windowStart)
        _ = handler.execute(.undo)
        XCTAssertEqual(t.windowStart, cal.startOfDay(for: now))
        XCTAssertEqual(t.dueDate, at(3, 0, 0))
    }

    func testTomorrow_OnlyForOpenTasksWithADateNotDueTomorrowAlready() {
        XCTAssertNil(TaskLater.tomorrowChanges(for: task("Irgendwann", due: nil), now: now))
        XCTAssertNil(TaskLater.tomorrowChanges(for: task("Schon morgen", due: at(1, 10)), now: now))
        XCTAssertNotNil(TaskLater.tomorrowChanges(for: task("Heute", due: at(0, 10)), now: now))
        XCTAssertNotNil(TaskLater.tomorrowChanges(for: task("Übermorgen", due: at(2, 10)), now: now))
    }

    func testTomorrow_NoCounterAndNoComment() {
        let t = task("Steuer", due: at(0, 17, 30))
        let prefsBefore = all(Preference.self).count
        for day in 0..<3 { TaskLater.moveToTomorrow(taskID: t.id, modelContext: context, now: at(day, 18)) }
        XCTAssertEqual(t.dueDate, at(3, 17, 30))
        XCTAssertEqual(all(Preference.self).count, prefsBefore)
        XCTAssertTrue(all(ChatMessage.self).isEmpty)
    }

    // MARK: Shown reminders go with the task

    func testStaleReminders_DoneDeletedOrMovedGoOpenStays() {
        let open = task("Offen", due: at(0, 17, 30))
        let done = task("Erledigt", due: at(0, 17, 30))
        let moved = task("Verschoben", due: at(0, 17, 30))
        _ = handler.execute(.completeTask(id: done.id))
        TaskLater.moveToTomorrow(taskID: moved.id, modelContext: context, now: now)
        let goneID = UUID()
        let shown = now.addingTimeInterval(-60)
        let delivered = [
            (id: "task_reminder_\(open.id.uuidString)", date: shown),
            (id: "task_reminder_\(done.id.uuidString)", date: shown),
            (id: "task_later_\(moved.id.uuidString)", date: shown),
            (id: "task_due_\(goneID.uuidString)", date: shown),
            (id: "event_reminder_\(goneID.uuidString)", date: shown),
        ]
        let stale = TaskLater.staleReminders(delivered: delivered, tasks: all(DONNATask.self).map(TaskLater.TaskState.init))
        XCTAssertEqual(Set(stale), [
            "task_reminder_\(done.id.uuidString)", "task_later_\(moved.id.uuidString)", "task_due_\(goneID.uuidString)",
        ])
    }

    func testBothPathsBuildTheSameReminder() {
        // rescheduleAll and scheduleTaskReminder both use NotificationPlanner.taskReminder.
        let t = task("Steuer", due: at(0, 18, 30))
        let single = NotificationPlanner.taskReminder(for: t, settings: settings(), sleep: nil, now: now)
        XCTAssertEqual(plan(), [single].compactMap { $0 })
    }
}
