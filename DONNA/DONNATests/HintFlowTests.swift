import XCTest
import SwiftData
@testable import DONNA

/// The whole way: the monitor finds something, posts the hint, the first button is tapped.
@MainActor
final class HintFlowTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private var savedKeys: [String: Any?] = [:]
    private let keys = ["proactive_seen_keys_v2", "pattern_series_asked", "reasked_question_ids"]
    private var handler: CommandHandler { CommandHandler(modelContext: context) }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        for key in keys { savedKeys[key] = UserDefaults.standard.object(forKey: key); UserDefaults.standard.removeObject(forKey: key) }
        DONNAUndoManager.shared.clear()
    }
    override func tearDown() async throws {
        for (key, value) in savedKeys { UserDefaults.standard.set(value ?? nil, forKey: key) }
    }

    private func at(_ day: Int, _ hour: Int) -> Date {
        cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
    }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }

    private func tap(_ label: String, kind: HintKind, line: UInt = #line) {
        ProactiveMonitor().run(modelContext: context)
        let hints = all(ChatMessage.self).filter { $0.actionsJSON != nil }
        XCTAssertEqual(hints.count, 1, "one at a time", line: line)
        guard let message = hints.first, let payload = HintPayload(message: message),
              let action = payload.actions.first(where: { $0.label.contains(label) }) else {
            return XCTFail(all(ChatMessage.self).map { $0.content + " " + ($0.actionsJSON ?? "-") }.joined(separator: "\n"), line: line)
        }
        XCTAssertEqual(payload.kind, kind, line: line)
        XCTAssertNil(InteractionOrchestrator(modelContext: context).perform(action, on: message), line: line)
        XCTAssertFalse(all(ChatMessage.self).contains { $0.content.contains("geht nicht mehr") }, line: line)
    }

    func testConflictIsMoved() {
        for (title, from, to) in [("A", 12, 14), ("B", 13, 14)] {
            _ = handler.execute(.createEvent(title: title, start: at(2, from), end: at(2, to), locked: false, notes: nil))
        }
        tap("„B“ auf 14:00", kind: .conflict)
        XCTAssertEqual(all(CalendarEvent.self).first { $0.title == "B" }.map { cal.component(.hour, from: $0.startTime) }, 14)
    }

    func testForgottenRoutineDoneAndSkipped() {
        for label in ["Erledigt", "Auslassen"] {
            for message in all(ChatMessage.self) { context.delete(message) }
            for old in all(RoutineOccurrence.self) { context.delete(old) }
            UserDefaults.standard.removeObject(forKey: "proactive_seen_keys_v2")
            let routine = Routine(title: "Lesen \(label)", frequency: .daily, durationMinutes: 20)
            context.insert(routine)
            for day in [-3, -2] { context.insert(RoutineOccurrence(routine: routine, scheduledDate: at(day, 18))) }
            try? context.save()
            tap(label, kind: .routine)
            XCTAssertFalse(all(RoutineOccurrence.self).contains { $0.status == .scheduled }, label)
        }
    }

    func testRepeatedEventBecomesASeries() {
        for week in [1, 2, 3] { context.insert(CalendarEvent(title: "Chor", startTime: at(-7 * week, 19), endTime: at(-7 * week, 20))) }
        try? context.save()
        tap("Als Serie", kind: .series)
        let series = all(CalendarEvent.self).filter { $0.seriesID != nil }
        XCTAssertTrue(series.contains { $0.startTime > Date() })
        // No second entry on a day that already had one.
        let days = all(CalendarEvent.self).map { cal.startOfDay(for: $0.startTime) }
        XCTAssertEqual(days.count, Set(days).count)
    }

    func testOldTaskGetsADate() {
        let task = DONNATask(title: "Steuer", createdAt: at(-10, 12))
        context.insert(task)
        try? context.save()
        tap("Morgen um", kind: .someday)
        XCTAssertTrue(task.dueTimeIncluded)
        XCTAssertTrue(task.dueDate.map(cal.isDateInTomorrow) == true)
    }

    func testYearlyVisitBecomesATask() {
        context.insert(CalendarEvent(title: "Zahnarzt", startTime: at(-340, 10), endTime: at(-340, 11)))
        try? context.save()
        tap("Aufgabe anlegen", kind: .checkup)
        XCTAssertEqual(all(DONNATask.self).map(\.title), ["Zahnarzt: neuen Termin machen"])
    }

    /// `TEST_RUNNER_DONNA_STORE=/copy.store`: opens a copy of a real database with this version.
    func testOpensAnExistingStore() throws {
        guard let path = ProcessInfo.processInfo.environment["DONNA_STORE"] else { throw XCTSkip("no store given") }
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        let store = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: URL(fileURLWithPath: path))])
        let c = store.mainContext
        print("STORE tasks \(try c.fetchCount(FetchDescriptor<DONNATask>())) events \(try c.fetchCount(FetchDescriptor<CalendarEvent>())) routines \(try c.fetchCount(FetchDescriptor<Routine>())) messages \(try c.fetchCount(FetchDescriptor<ChatMessage>()))")
    }
}
