import XCTest
import SwiftData
@testable import DONNA

// A3 before run 3: everything that runs on its own can also run at a given time, with its
// own storage for seen keys and preferences. Without arguments: the real clock, as before.

@MainActor
final class SimulatedClockTests: XCTestCase {
    private var suites: [String] = []
    private var containers: [ModelContainer] = []
    private let cal = Calendar.current

    private func store() -> UserDefaults {
        let name = "SimulatedClockTests-\(UUID().uuidString)"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }
    private func context() throws -> ModelContext {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        containers.append(container)
        return container.mainContext
    }
    private func messages(_ c: ModelContext) -> [ChatMessage] { (try? c.fetch(FetchDescriptor<ChatMessage>())) ?? [] }

    override func tearDown() async throws {
        for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
        suites = []
        containers = []
    }

    func testDefaultIsTheRealClockAndTheStandardStore() {
        let monitor = ProactiveMonitor()
        XCTAssertLessThan(abs(monitor.clock().timeIntervalSinceNow), 2)
        XCTAssertTrue(monitor.defaults === UserDefaults.standard)
    }

    func testBriefingAtAGivenTimeWithItsOwnStore() throws {
        let c = try context()
        let defaults = store()
        defaults.set(true, forKey: NotificationSettings.briefingEnabledKey)
        let day = cal.date(from: DateComponents(year: 2027, month: 3, day: 10))!
        var t = cal.date(bySettingHour: 7, minute: 0, second: 0, of: day)!
        let monitor = ProactiveMonitor(now: { t }, defaults: defaults)
        monitor.generateMorningBriefingIfDue(modelContext: c)
        XCTAssertTrue(messages(c).isEmpty, "before 7:30")
        t = cal.date(bySettingHour: 8, minute: 0, second: 0, of: day)!
        monitor.generateMorningBriefingIfDue(modelContext: c)
        XCTAssertEqual(messages(c).count, 1)
        XCTAssertEqual(messages(c).first?.timestamp, t, "stamped with the simulated time")
        monitor.generateMorningBriefingIfDue(modelContext: c)
        XCTAssertEqual(messages(c).count, 1, "once a day")
        XCTAssertFalse(UserDefaults.standard.bool(forKey: "briefing_generated_2027-03-10"), "the app's own store is untouched")
        t = cal.date(byAdding: .day, value: 1, to: t)!
        monitor.generateMorningBriefingIfDue(modelContext: c)
        XCTAssertEqual(messages(c).count, 2, "next simulated day")
    }

    func testSeenKeysArePerPerson() throws {
        let t = cal.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: 12))!
        let hint = Hint(key: "test_same_key", kind: .routine, text: "Test", actions: [])
        let a = ProactiveMonitor(now: { t }, defaults: store()), b = ProactiveMonitor(now: { t }, defaults: store())
        let ca = try context(), cb = try context()
        XCTAssertTrue(a.post(hint, modelContext: ca))
        XCTAssertTrue(b.post(hint, modelContext: cb), "the other person has never seen it")
        let a2 = ProactiveMonitor(now: { t.addingTimeInterval(3 * 86_400) }, defaults: a.defaults)
        for m in messages(ca) { m.isRead = true; m.actionsJSON = nil }
        XCTAssertFalse(a2.post(hint, modelContext: ca), "same person, same week")
        let a3 = ProactiveMonitor(now: { t.addingTimeInterval(8 * 86_400) }, defaults: a.defaults)
        XCTAssertTrue(a3.post(hint, modelContext: ca), "a week later on the simulated clock")
    }

    func testWeeklySummaryOnASimulatedSunday() throws {
        let c = try context()
        let sunday = cal.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: 20))!
        XCTAssertEqual(cal.component(.weekday, from: sunday), 1)
        let monitor = ProactiveMonitor(now: { sunday }, defaults: store())
        monitor.generateWeeklySummaryIfDue(modelContext: c)
        XCTAssertEqual(messages(c).count, 1)
        ProactiveMonitor(now: { sunday.addingTimeInterval(-86_400) }, defaults: store()).generateWeeklySummaryIfDue(modelContext: c)
        XCTAssertEqual(messages(c).count, 1, "not on Saturday")
    }

    func testRunUsesTheGivenTimeForForgottenRoutines() throws {
        let c = try context()
        let start = cal.date(from: DateComponents(year: 2027, month: 3, day: 1, hour: 9))!
        _ = CommandHandler(modelContext: c, now: { start }).execute(.createRoutine(definition: RoutineDefinition(
            title: "Lesen", frequency: .daily, preferredTimeOfDay: cal.date(bySettingHour: 18, minute: 0, second: 0, of: start), durationMinutes: 30, startDate: start)))
        ProactiveMonitor(now: { start }, defaults: store()).run(modelContext: c)
        XCTAssertFalse(messages(c).contains { $0.content.contains("Lesen") }, "nothing open yet")
        let later = start.addingTimeInterval(4 * 86_400)
        ProactiveMonitor(now: { later }, defaults: store()).run(modelContext: c)
        XCTAssertTrue(messages(c).contains { $0.content.contains("„Lesen“") }, messages(c).map(\.content).joined(separator: " | "))
    }

    func testChatPassesItsClockToTheCheckIn() async throws {
        let c = try context()
        let sunday = cal.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: 18))!
        let chat = InteractionOrchestrator(modelContext: c, persistsCheckIn: false, now: { sunday })
        await chat.process(userInput: "wochenrückblick")
        XCTAssertTrue(messages(c).allSatisfy { $0.timestamp == sunday }, "every message on the simulated clock")
    }
}
