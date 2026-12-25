import XCTest
import SwiftData
@testable import DONNA

/// „Muss sein“ at three different times took 3 × 21 = 63 slots on every planning, so tasks,
/// appointments, mornings and routines got none, even when DONNA was opened every day.
@MainActor
final class MustCrowdingTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    /// Monday 11.01.2027, 06:00.
    private let start = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 11, hour: 6))!
    private lazy var now = start
    private var handler: CommandHandler { CommandHandler(modelContext: context, now: { [now] in now }) }
    private let settings = NotificationSettings(morning: DateComponents(hour: 7, minute: 30), evening: DateComponents(hour: 20, minute: 30), followUps: true)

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
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: start)!)!
    }

    private func plan(limit: Int = NotificationPlanner.maxPending) -> [PlannedNotification] {
        NotificationPlanner.plan(modelContext: context, settings: settings, now: now, limit: limit)
    }

    /// „Muss sein“ at the given hours, a daily routine, 10 tasks and 20 appointments over a month.
    private func setUpWeek(mustHours: [Int]) {
        for (i, hour) in mustHours.enumerated() {
            _ = handler.execute(.createRoutine(definition: RoutineDefinition(
                title: "Muss \(i)", frequency: .daily, preferredTimeOfDay: at(0, hour), durationMinutes: 5, startDate: at(0, 0), kind: .must)))
        }
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lesen", frequency: .daily, preferredTimeOfDay: at(0, 21), durationMinutes: 30, startDate: at(0, 0))))
        for i in 0..<20 {
            let day = i * 3 / 2, hour = i % 2 == 0 ? 10 : 15
            _ = handler.execute(.createEvent(title: "Termin \(i)", start: at(day, hour, 30), end: at(day, hour + 1, 30), locked: false, notes: nil))
        }
        for i in 0..<10 {
            _ = handler.execute(.createTask(title: "Aufgabe \(i)", dueDate: at(3 * i + 2, 17), priority: .none, dueTimeIncluded: true))
        }
        DONNAUndoManager.shared.clear()
    }

    private func isAsked(_ item: PlannedNotification) -> Bool { item.id.hasPrefix("task_") || item.id.hasPrefix("event_reminder_") }
    private func isMustOnTime(_ item: PlannedNotification) -> Bool { item.id.hasPrefix("must_") && item.id.hasSuffix("_0") }

    private func note(_ line: String) {
        guard let path = ProcessInfo.processInfo.environment["MUSTCROWD_LOG"],
              let handle = FileHandle(forWritingAtPath: path) ?? { FileManager.default.createFile(atPath: path, contents: nil); return FileHandle(forWritingAtPath: path) }() else { return }
        handle.seekToEndOfFile(); handle.write(Data((line + "\n").utf8)); try? handle.close()
    }

    private static let cases: [[Int]] = [[8], [8, 14], [8, 13, 19], [7, 10, 13, 16, 19]]

    // MARK: Not opened for three weeks: one plan has to carry everything

    func testNotOpenedForThreeWeeks() async throws {
        for hours in Self.cases {
            try await setUp()
            now = start
            setUpWeek(mustHours: hours)
            let items = plan(), all = plan(limit: 10_000)
            let ids = Set(items.map(\.id))
            let label = "\(hours.count) times a day"
            XCTAssertLessThanOrEqual(items.count, NotificationPlanner.maxPending, label)
            let week = at(7, 6), two = at(2, 6)
            // 1. „Muss sein“ on time, next 7 days.
            for item in all where isMustOnTime(item) && item.date < week { XCTAssertTrue(ids.contains(item.id), "\(label): Muss sein \(item.date)") }
            // 2. Tasks, appointments and birthdays of the next 7 days.
            for item in all where isAsked(item) && item.date < week { XCTAssertTrue(ids.contains(item.id), "\(label): \(item.body)") }
            // 3. Mornings, routines and evenings of the next 2 days.
            for item in all where item.date < two && (item.id.hasPrefix("morning_") || item.id.hasPrefix("evening_") || item.id.hasPrefix("routine_")) {
                XCTAssertTrue(ids.contains(item.id), "\(label): \(item.id) \(item.date)")
            }
            // Up to three times a day: „Muss sein“ without a gap for at least 14 days.
            if hours.count <= 3 {
                for item in all where isMustOnTime(item) && item.date < at(14, 6) { XCTAssertTrue(ids.contains(item.id), "\(label): no gap, \(item.date)") }
            }
            // Room for what comes after the first week.
            let later = items.filter { isAsked($0) && $0.date >= week }.count
            if hours.count <= 2 { XCTAssertGreaterThanOrEqual(later, 10, label) }
            // The last „Muss sein“ says that DONNA has to be opened, and only that one.
            let lastMust = items.filter { $0.id.hasPrefix("must_") }.max { $0.date < $1.date }
            XCTAssertTrue(lastMust?.body.hasSuffix(NotificationPlanner.continueHint) == true, label)
            XCTAssertEqual(items.filter { $0.body.contains("Öffne DONNA") }.count, 1, label)
            let mustDays = Set(items.filter(isMustOnTime).map { cal.startOfDay(for: $0.date) }).count
            note("\(label): \(items.count) planned, Muss sein on \(mustDays) days, later tasks/appointments \(later), rest of two days \(items.filter { $0.date < two && !isAsked($0) && !$0.id.hasPrefix("must_") }.count)")
        }
    }

    // MARK: Opened every day: the next day is always complete

    func testOpenedEveryDay() async throws {
        for hours in Self.cases {
            try await setUp()
            now = start
            setUpWeek(mustHours: hours)
            for day in 0..<21 {
                now = at(day, 7, 15)
                _ = handler.execute(.extendRoutineOccurrences)
                let items = plan(), all = plan(limit: 10_000)
                let ids = Set(items.map(\.id))
                let next = now.addingTimeInterval(24 * 3600)
                for item in all where item.date < next { XCTAssertTrue(ids.contains(item.id), "\(hours.count) times, day \(day): \(item.id) missing") }
                XCTAssertTrue(items.contains { $0.id.hasPrefix("morning_") && $0.date < next }, "\(hours.count) times, day \(day): morning")
                XCTAssertTrue(items.contains { $0.id.hasPrefix("routine_reminder_") && $0.date < next }, "\(hours.count) times, day \(day): routine")
                XCTAssertTrue(items.contains { $0.id.hasPrefix("evening_") && $0.date < next }, "\(hours.count) times, day \(day): evening")
                XCTAssertLessThanOrEqual(items.count, NotificationPlanner.maxPending)
            }
        }
    }
}
