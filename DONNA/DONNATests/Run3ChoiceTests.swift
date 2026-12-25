import XCTest
import SwiftData
@testable import DONNA

// Step 6 after run 3: fewer choices (R3-24 to R3-27). Clock: Monday 4.1.2027.
@MainActor
final class Run3ChoiceTests: XCTestCase {
    private let cal = Calendar.current
    private let now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 12))!
    private func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now))! }

    // R3-24: the date field only shows for a day none of the chips names.
    func testDateFieldOnlyForAnotherDay() {
        XCTAssertFalse(TaskEditorSheet.needsDateField(DONNATask(title: "Ohne"), now: now))
        XCTAssertFalse(TaskEditorSheet.needsDateField(DONNATask(title: "Heute", dueDate: day(0)), now: now))
        XCTAssertFalse(TaskEditorSheet.needsDateField(DONNATask(title: "Morgen", dueDate: day(1)), now: now))
        XCTAssertTrue(TaskEditorSheet.needsDateField(DONNATask(title: "Freitag", dueDate: day(4)), now: now))
        XCTAssertTrue(TaskEditorSheet.needsDateField(DONNATask(title: "Gestern", dueDate: day(-1)), now: now))
    }

    // R3-24: the switch is gone, but a window of its own stays and shows its end date.
    func testOwnWindowKeepsItsDateField() {
        let week = TaskWindow.thisWeek(from: now)
        let thisWeek = DONNATask(title: "Diese Woche", dueDate: week.end)
        thisWeek.windowStart = week.start
        XCTAssertFalse(TaskEditorSheet.needsDateField(thisWeek, now: now), "the chip „Diese Woche“ names it")

        let next = TaskWindow.nextWeek(from: now)
        let nextWeek = DONNATask(title: "Nächste Woche", dueDate: next.end)
        nextWeek.windowStart = next.start
        XCTAssertFalse(TaskEditorSheet.needsDateField(nextWeek, now: now))

        let own = DONNATask(title: "Bis Donnerstag", dueDate: day(10))
        own.windowStart = day(2)
        XCTAssertTrue(TaskEditorSheet.needsDateField(own, now: now), "an own window keeps its field")
    }

    // R3-26: one word for one thing.
    func testOneWordForOneThing() {
        XCTAssertEqual(RoutineKind.build.title, "Darf mal ausfallen")
        XCTAssertFalse(RoutineKind.build.explanation.contains("Darf mal ausfallen"), "the title is not repeated below it")
        XCTAssertEqual(AppTab.settings.title, "Einstellungen")
    }

    // R3-27: without the „Speicher“ page the stored retention still decides, nothing goes earlier.
    func testRetentionKeepsStoredValues() {
        let d = UserDefaults.standard
        let hot = d.object(forKey: DataLifecycleManager.hotPeriodMonthsKey)
        let chat = d.object(forKey: DataLifecycleManager.chatHistoryMonthsKey)
        defer {
            d.set(hot, forKey: DataLifecycleManager.hotPeriodMonthsKey)
            d.set(chat, forKey: DataLifecycleManager.chatHistoryMonthsKey)
        }
        d.removeObject(forKey: DataLifecycleManager.hotPeriodMonthsKey)
        d.removeObject(forKey: DataLifecycleManager.chatHistoryMonthsKey)
        XCTAssertEqual(DataLifecycleManager.hotPeriodMonths, 6)
        XCTAssertEqual(DataLifecycleManager.chatHistoryMonths, 3)
        d.set(12, forKey: DataLifecycleManager.hotPeriodMonthsKey)
        d.set(6, forKey: DataLifecycleManager.chatHistoryMonthsKey)
        XCTAssertEqual(DataLifecycleManager.hotPeriodMonths, 12)
        XCTAssertEqual(DataLifecycleManager.chatHistoryMonths, 6)
    }

    // R3-24: „Mo–Fr“ is „Bestimmte Tage“ with the working days; such a routine is still a weekday routine.
    func testWorkdaysStayWeekdays() {
        XCTAssertEqual(RoutineEditorSheet.workdays, [2, 3, 4, 5, 6])
        let routine = Routine(title: "Laufen", frequency: .weekdays, durationMinutes: 30)
        XCTAssertEqual(routine.frequencyLabel, "Mo–Fr")
    }
}
