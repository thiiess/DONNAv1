import XCTest
import SwiftData
@testable import DONNA

/// Before the alpha: what the user asked for always comes, even if DONNA stays closed.
/// Task reminders used to be cut after two days with the routine reminders, so a task with a time
/// in six days was never announced; tasks without a time and birthdays only lived in the morning
/// notification, which stops after five days.
@MainActor
final class AskedRemindersTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    /// Monday 11.01.2027, 06:00.
    private var now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 11, hour: 6))!
    private var handler: CommandHandler { CommandHandler(modelContext: context, now: { [now] in now }) }
    private let morning = NotificationSettings(morning: DateComponents(hour: 7, minute: 30), evening: DateComponents(hour: 20, minute: 30), followUps: true)
    private let noMorning = NotificationSettings(evening: DateComponents(hour: 20, minute: 30), followUps: true)

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
    }

    private func at(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: now)!)!
    }

    private func plan(_ settings: NotificationSettings) -> [PlannedNotification] {
        NotificationPlanner.plan(modelContext: context, settings: settings, now: now)
    }

    @discardableResult
    private func task(_ title: String, due: Date, time: Bool = true, windowStart: Date? = nil) -> DONNATask {
        _ = handler.execute(.createTask(title: title, dueDate: due, priority: .none, dueTimeIncluded: time, windowStart: windowStart))
        return ((try? context.fetch(FetchDescriptor<DONNATask>())) ?? []).first { $0.title == title }!
    }

    private func birthday(_ title: String, on offset: Int) {
        let day = cal.startOfDay(for: at(offset, 0))
        _ = handler.execute(.createEvent(title: title, start: day, end: at(offset, 23, 59), locked: true, notes: nil, isAnnual: true))
    }

    private func must(_ title: String, hour: Int) {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: title, frequency: .daily, preferredTimeOfDay: at(0, hour), durationMinutes: 5, startDate: at(0, 0), kind: .must)))
    }

    private func local(_ date: Date) -> DateComponents { cal.dateComponents([.year, .month, .day, .hour, .minute], from: date) }

    // MARK: Tasks with a time

    func testTaskWithATimeComesIn3_6And20DaysWithoutOpeningTheApp() {
        for offset in [3, 6, 20] { task("Aufgabe \(offset)", due: at(offset, 14)) }
        for settings in [morning, noMorning] {
            let reminders = plan(settings).filter { $0.id.hasPrefix("task_reminder_") }
            for offset in [3, 6, 20] {
                let item = reminders.first { $0.body == "Aufgabe \(offset)" }
                XCTAssertEqual(item?.date, at(offset, 13, 30), "task in \(offset) days")
                XCTAssertNotNil(item?.taskID, "keeps its Erledigt button")
            }
        }
    }

    func testRoutineRemindersFollowUpsAndEveningsStillStopAfterTwoDays() {
        let routine = Routine(title: "Lesen", frequency: .daily, preferredTimeOfDay: at(0, 21), durationMinutes: 30)
        context.insert(routine)
        for offset in 0..<10 { context.insert(RoutineOccurrence(routine: routine, scheduledDate: at(offset, 21))) }
        task("Steuer", due: at(9, 18))
        let items = plan(morning)
        let two = cal.date(byAdding: .day, value: NotificationPlanner.fullDays, to: now)!
        XCTAssertFalse(items.contains { $0.date >= two && ($0.id.hasPrefix("routine_") || $0.id.hasPrefix("evening_")) })
        XCTAssertTrue(items.contains { $0.id.hasPrefix("task_reminder_") && $0.date == at(9, 17, 30) })
    }

    // MARK: Tasks without a time

    func testTaskWithoutATimeIsNamedInTheMorningThenAtNine() {
        task("Nah", due: at(3, 0), time: false)
        task("Mittel", due: at(6, 0), time: false)
        task("Weit", due: at(20, 0), time: false)
        let items = plan(morning)
        // Day 3 still has the morning overview: it names the task, no second notification that day.
        XCTAssertFalse(items.contains { $0.id.hasPrefix("task_due_") && $0.body == "Nah" })
        XCTAssertTrue(items.contains { $0.id.hasPrefix("morning_") && cal.isDate($0.date, inSameDayAs: at(3, 0)) && $0.body.contains("Nah") })
        // From then on there is no morning notification: one of its own at 9:00.
        XCTAssertEqual(items.first { $0.id.hasPrefix("task_due_") && $0.body == "Mittel" }?.date, at(6, 9))
        XCTAssertEqual(items.first { $0.id.hasPrefix("task_due_") && $0.body == "Weit" }?.date, at(20, 9))
        XCTAssertFalse(items.contains { $0.id.hasPrefix("morning_") && cal.isDate($0.date, inSameDayAs: at(6, 0)) })
    }

    func testNineOClockWaitsForWakingTime() {
        context.insert(SleepWindow(date: at(0, 0), bedtime: at(0, 1), wakeTime: at(0, 10)))
        task("Weit", due: at(12, 0), time: false)
        birthday("Geburtstag Oma", on: 14)
        let items = plan(morning)
        XCTAssertEqual(items.first { $0.body == "Weit" }?.date, at(12, 10))
        XCTAssertEqual(items.first { $0.body == "Geburtstag Oma" }?.date, at(14, 10))
    }

    func testTaskWithATimeWindowIsRemindedOnceOnItsLastDay() {
        let t = task("Steuererklärung", due: at(12, 0), time: false, windowStart: at(8, 0))
        XCTAssertTrue(t.isWindow)
        for settings in [morning, noMorning] {
            let items = plan(settings).filter { $0.taskID == t.id }
            XCTAssertEqual(items.map(\.date), [at(12, 9)])
        }
    }

    // MARK: Birthdays

    func testBirthdayInTenDaysComesWithTheMorningSwitchedOnAndOff() {
        birthday("Geburtstag Lea", on: 10)
        for settings in [morning, noMorning] {
            let items = plan(settings).filter { $0.body.contains("Geburtstag Lea") }
            XCTAssertEqual(items.map(\.date), [at(10, 9)], settings.morning == nil ? "morning off" : "morning on")
            XCTAssertEqual(items.first?.title, "Heute")
        }
    }

    func testBirthdaySoonIsInTheMorningOnlyNeverTwice() {
        birthday("Geburtstag Max", on: 2)
        // The evening before may say „Morgen: …“; on the day itself it is named once.
        let onDay = { (items: [PlannedNotification]) in items.filter { $0.body.contains("Geburtstag Max") && self.cal.isDate($0.date, inSameDayAs: self.at(2, 0)) } }
        let on = onDay(plan(morning))
        XCTAssertEqual(on.map(\.id), on.filter { $0.id.hasPrefix("morning_") }.map(\.id))
        XCTAssertEqual(on.count, 1)
        let off = onDay(plan(noMorning))
        XCTAssertEqual(off.map(\.date), [at(2, 9)])
    }

    func testNeverTwiceOnTheSameDay() {
        for offset in 0..<30 { task("T\(offset)", due: at(offset, 0), time: false) }
        birthday("Geburtstag Ida", on: 4)
        birthday("Geburtstag Jan", on: 17)
        for settings in [morning, noMorning] {
            let items = plan(settings)
            for offset in 0..<30 {
                let named = items.filter { cal.isDate($0.date, inSameDayAs: at(offset, 0)) && ($0.body == "T\(offset)" || $0.body.contains("T\(offset) ") || $0.body.contains("T\(offset).") || $0.body.contains("T\(offset),")) }
                XCTAssertLessThanOrEqual(named.count, 1, "day \(offset): \(named.map(\.id))")
            }
        }
    }

    // MARK: The limit of 64

    func testThreeMustADayFortyAppointmentsAndTenTasks() {
        must("Tablette", hour: 7); must("Vitamine", hour: 13); must("Spray", hour: 19)
        for i in 0..<40 { _ = handler.execute(.createEvent(title: "Termin \(i)", start: at(i % 28, 10 + i % 3), end: at(i % 28, 11 + i % 3), locked: false, notes: nil)) }
        for i in 0..<10 { task("Aufgabe \(i)", due: at(2 * i + 1, 16)) }
        let items = plan(morning)
        XCTAssertLessThanOrEqual(items.count, NotificationPlanner.maxPending)
        let all = NotificationPlanner.plan(modelContext: context, settings: morning, now: now, limit: 10_000)
        let ids = Set(items.map(\.id))
        let week = at(7, 6)
        // „Muss sein“ on time and everything that was asked for in the first week, then the next two days.
        for item in all where item.date < week && ((item.id.hasPrefix("must_") && item.id.hasSuffix("_0")) || item.id.hasPrefix("task_") || item.id.hasPrefix("event_reminder_")) {
            XCTAssertTrue(ids.contains(item.id), "first week: \(item.id) \(item.date)")
        }
        for item in all where item.date < at(2, 6) && (item.id.hasPrefix("morning_") || item.id.hasPrefix("evening_")) { XCTAssertTrue(ids.contains(item.id), item.id) }
        // 14 appointments in the first week leave „Muss sein“ without a gap for 11 days, not 14.
        let mustDays = Set(items.filter { $0.id.hasPrefix("must_") && $0.id.hasSuffix("_0") }.map { cal.startOfDay(for: $0.date) })
        for day in 0..<11 { XCTAssertTrue(mustDays.contains(cal.startOfDay(for: at(day, 0))), "day \(day)") }
        XCTAssertEqual(items.filter { $0.body.contains("Öffne DONNA") }.count, 1)
    }

    func testThreeMustAtOneTimeLeaveRoomAndTasksComeBeforeEverythingElse() {
        must("Tablette", hour: 8); must("Vitamine", hour: 8); must("Eisen", hour: 8)
        for i in 0..<40 { _ = handler.execute(.createEvent(title: "Termin \(i)", start: at(i % 28, 10 + i % 3), end: at(i % 28, 11 + i % 3), locked: false, notes: nil)) }
        for i in 0..<10 { task("Aufgabe \(i)", due: at(2 * i + 1, 16)) }
        task("Ohne Zeit", due: at(1, 0), time: false)
        let items = plan(morning)
        XCTAssertLessThanOrEqual(items.count, NotificationPlanner.maxPending)
        let musts = items.filter { $0.id.hasPrefix("must_") && $0.id.hasSuffix("_0") }
        XCTAssertEqual(musts.count, 21, "one grouped notification a day for three weeks")
        // Tasks and appointments by date: the planned ones are the earliest ones.
        let asked = items.filter { $0.id.hasPrefix("task_") || $0.id.hasPrefix("event_reminder_") }.sorted { $0.date < $1.date }
        XCTAssertGreaterThanOrEqual(asked.count, 30)
        let all = NotificationPlanner.plan(modelContext: context, settings: morning, now: now, limit: 1000)
            .filter { $0.id.hasPrefix("task_") || $0.id.hasPrefix("event_reminder_") }.sorted { $0.date < $1.date }
        XCTAssertEqual(asked.map(\.id), Array(all.prefix(asked.count)).map(\.id))
        XCTAssertTrue(asked.contains { $0.body == "Aufgabe 9" } || asked.count < all.count)
        // The morning that names „Ohne Zeit“ is kept, even when there is no room for the others.
        XCTAssertTrue(items.contains { $0.id.hasPrefix("morning_") && $0.body.contains("Ohne Zeit") })
        XCTAssertEqual(items.filter { $0.body.contains("Öffne DONNA") }.count, 1)
    }

    // MARK: Calendar edges

    func testMonthChange() {
        now = cal.date(from: DateComponents(year: 2027, month: 1, day: 28, hour: 6))!
        task("Miete", due: cal.date(from: DateComponents(year: 2027, month: 2, day: 5, hour: 15))!)
        task("Ummelden", due: cal.date(from: DateComponents(year: 2027, month: 2, day: 9))!, time: false)
        birthday("Geburtstag Paul", on: 13)
        let items = plan(morning)
        XCTAssertEqual(items.first { $0.body == "Miete" }.map { local($0.date) }, DateComponents(year: 2027, month: 2, day: 5, hour: 14, minute: 30))
        XCTAssertEqual(items.first { $0.body == "Ummelden" }.map { local($0.date) }, DateComponents(year: 2027, month: 2, day: 9, hour: 9, minute: 0))
        XCTAssertEqual(items.first { $0.body == "Geburtstag Paul" }.map { local($0.date) }, DateComponents(year: 2027, month: 2, day: 10, hour: 9, minute: 0))
    }

    func testClockChange() {
        // Summer time starts on Sunday 28.03.2027 in Germany.
        now = cal.date(from: DateComponents(year: 2027, month: 3, day: 22, hour: 6))!
        task("Steuer", due: cal.date(from: DateComponents(year: 2027, month: 3, day: 30, hour: 10))!)
        task("Gießen", due: cal.date(from: DateComponents(year: 2027, month: 3, day: 28))!, time: false)
        birthday("Geburtstag Mia", on: 7)   // 29.03.
        let items = plan(morning)
        XCTAssertEqual(items.first { $0.body == "Steuer" }.map { local($0.date) }, DateComponents(year: 2027, month: 3, day: 30, hour: 9, minute: 30))
        XCTAssertEqual(items.first { $0.body == "Gießen" }.map { local($0.date) }, DateComponents(year: 2027, month: 3, day: 28, hour: 9, minute: 0))
        XCTAssertEqual(items.first { $0.body == "Geburtstag Mia" }.map { local($0.date) }, DateComponents(year: 2027, month: 3, day: 29, hour: 9, minute: 0))
        // The single-task path builds the same reminder as the whole plan.
        let steuer = ((try? context.fetch(FetchDescriptor<DONNATask>())) ?? []).first { $0.title == "Gießen" }!
        let single = NotificationPlanner.taskReminder(for: steuer, settings: morning, sleep: nil, now: now)
        XCTAssertEqual(single, items.first { $0.body == "Gießen" })
    }
}
