import XCTest
import SwiftData
@testable import DONNA

/// Entries from other calendars: considered everywhere, never stored, changed or shared.
@MainActor
final class ExternalCalendarTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private var handler: CommandHandler { CommandHandler(modelContext: context) }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        ExternalCalendars.shared.show([(id: "x", title: "Schicht", start: at(1, 12), end: at(1, 14), isAllDay: false, calendar: "Arbeit", notes: nil)])
    }
    override func tearDown() async throws { ExternalCalendars.shared.show([]) }

    private func at(_ day: Int, _ hour: Int) -> Date {
        cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
    }
    private var stored: [CalendarEvent] { (try? context.fetch(FetchDescriptor<CalendarEvent>())) ?? [] }

    func testOverlapWarnsButDoesNotBlockAndNothingIsStored() {
        let result = handler.execute(.createEvent(title: "Lerngruppe", start: at(1, 13), end: at(1, 15), locked: false, notes: nil))
        guard case .success(let warning) = result else { return XCTFail("\(result)") }
        XCTAssertTrue(warning?.contains("Schicht") == true)
        XCTAssertEqual(stored.map(\.title), ["Lerngruppe"])
    }

    func testMessagesNamingAnExternalEventStayLocal() {
        _ = handler.execute(.postAssistantMessage(content: "Überschneidet sich mit „Schicht“.", outputType: .interpretation))
        _ = handler.execute(.postAssistantMessage(content: "Eingetragen.", outputType: .interpretation))
        let messages = ((try? context.fetch(FetchDescriptor<ChatMessage>())) ?? [])
        XCTAssertEqual(messages.first { $0.content.contains("Schicht") }?.isLocalOnly, true)
        XCTAssertEqual(messages.first { $0.content == "Eingetragen." }?.isLocalOnly, false)
    }

    func testOnlyTheOwnEventCanBeMoved() {
        _ = handler.execute(.createEvent(title: "Lerngruppe", start: at(1, 13), end: at(1, 15), locked: false, notes: nil))
        let all = (stored + ExternalCalendars.shared.events).sorted { $0.startTime < $1.startTime }
        let ways = ProactiveMonitor.waysOut(of: all[0], all[1], events: all, now: Date())
        XCTAssertEqual(ways.map(\.label), ["„Lerngruppe“ auf 14:00"])
    }

    func testBriefingNamesItAndNoReminderIsPlanned() {
        let text = ProactiveMonitor().buildMorningBriefingText(modelContext: context, referenceDate: at(1, 8))
        XCTAssertTrue(text.contains("Schicht"), text)
        var settings = NotificationSettings()
        settings.morning = nil; settings.evening = nil; settings.followUps = false
        XCTAssertTrue(NotificationPlanner.plan(modelContext: context, settings: settings).isEmpty)
    }

    func testWholeDaysAndStableIDs() {
        let start = cal.startOfDay(for: at(2, 0))
        let entry: ExternalCalendars.Entry = (id: "f", title: "Ferien", start: start, end: cal.date(byAdding: .day, value: 2, to: start)!, isAllDay: true, calendar: "Uni", notes: nil)
        ExternalCalendars.shared.show([entry, entry])
        let first = ExternalCalendars.shared.events
        XCTAssertEqual(first.count, 1)
        XCTAssertTrue(first[0].isMultiDay)
        XCTAssertTrue(first[0].occurs(on: at(3, 12)))
        XCTAssertFalse(first[0].occurs(on: at(4, 12)))
        ExternalCalendars.shared.show([entry])
        XCTAssertEqual(ExternalCalendars.shared.events[0].id, first[0].id)
    }
}
