import SwiftData
import XCTest
@testable import DONNA

/// Nothing in a message disappears silently: when the model answers only one part, clear things
/// to do become tasks without a date on the same card, and any other real content is named.
@MainActor
final class LeftoverTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
        AppRouter.shared.subject = nil
    }

    /// The model's answer: only the dentist, Wednesday 8:30.
    private var zahnarzt: String {
        let wednesday = (1...7).map { cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: Date()))! }.first { cal.component(.weekday, from: $0) == 4 }!
        let start = cal.date(bySettingHour: 8, minute: 30, second: 0, of: wednesday)!
        return SimpleEntry.json(.event("Zahnarzt", start, start.addingTimeInterval(3600)))
    }
    private func object(_ json: String) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]) ?? [:] }
    /// Titles of the tasks on the card; each must have no date.
    private func tasks(_ rest: (items: [String], unread: [String], place: String?)?, file: StaticString = #filePath, line: UInt = #line) -> [String] {
        (rest?.items ?? []).map(object).map { data in
            XCTAssertEqual(data["type"] as? String, "createTask", file: file, line: line)
            XCTAssertNil(data["dueDate"], "a task without a date", file: file, line: line)
            return data["title"] as? String ?? ""
        }
    }

    func testThingToDoAfterTheAppointmentBecomesATask() {
        let rest = SimpleEntry.complement(of: zahnarzt, text: "zahnarzt mi 8:30 und milch kaufen")
        XCTAssertEqual(tasks(rest), ["Milch kaufen"])
        XCTAssertEqual(rest?.unread, [])
    }

    func testThingToDoBeforeTheAppointment() {
        let rest = SimpleEntry.complement(of: zahnarzt, text: "milch kaufen und zahnarzt mi 8:30")
        XCTAssertEqual(tasks(rest), ["Milch kaufen"])
        XCTAssertEqual(rest?.unread, [])
    }

    func testSeveralThingsToDoWithCommas() {
        let rest = SimpleEntry.complement(of: zahnarzt, text: "paket abholen, mama anrufen, zahnarzt mi 8:30")
        XCTAssertEqual(tasks(rest), ["Paket abholen", "Mama anrufen"])
        XCTAssertEqual(rest?.unread, [])
    }

    func testOtherThingsToDo() {
        XCTAssertEqual(tasks(SimpleEntry.complement(of: zahnarzt, text: "zahnarzt mi 8:30, steuer machen")), ["Steuer machen"])
    }

    func testOrdinarySentenceHasNoLeftover() {
        XCTAssertNil(SimpleEntry.complement(of: zahnarzt, text: "ich hab morgen um 10 zahnarzt"))
        XCTAssertNil(SimpleEntry.complement(of: zahnarzt, text: "zahnarzt mi 8:30"))
    }

    func testFillerIsNotNamed() {
        XCTAssertNil(SimpleEntry.complement(of: zahnarzt, text: "zahnarzt mi 8:30 bitte"))
        XCTAssertNil(SimpleEntry.complement(of: zahnarzt, text: "ok zahnarzt mi 8:30 danke"))
    }

    func testPlaceBelongsToTheAppointment() {
        let rest = SimpleEntry.complement(of: zahnarzt, text: "zahnarzt mi 8:30 in der osterstraße")
        XCTAssertEqual(rest?.items, [], "not a task")
        XCTAssertEqual(rest?.unread, [], "not named as unread")
        XCTAssertEqual(rest?.place, "Osterstraße")
    }

    func testOtherContentIsNamed() {
        let rest = SimpleEntry.complement(of: zahnarzt, text: "zahnarzt mi 8:30 und das ding mit jonas")
        XCTAssertEqual(rest?.items, [])
        XCTAssertEqual(rest?.unread, ["das ding mit jonas"])
    }

    // MARK: On the device

    func testReadOnTheDeviceWithoutTheModel() async {
        XCTAssertEqual(SimpleEntry.read("zahnarzt mi 8:30 und milch kaufen")?.items.map(\.title), ["Zahnarzt", "Milch kaufen"])
        XCTAssertEqual(SimpleEntry.read("paket abholen, mama anrufen, zahnarzt mi 8:30")?.items.map(\.title), ["Paket abholen", "Mama anrufen", "Zahnarzt"])
        XCTAssertNil(SimpleEntry.read("milch kaufen"), "a lone thing to do goes the existing way")

        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        let before = ModelNetworkGate.blocked
        await chat.process(userInput: "zahnarzt mi 8:30 und milch kaufen")
        XCTAssertEqual(ModelNetworkGate.blocked, before, "no model request")
        XCTAssertEqual(chat.batchLines.count, 2)
        XCTAssertTrue(chat.batchLines.contains { $0.text.contains("Milch kaufen") }, chat.batchLines.map(\.text).joined(separator: " | "))
        chat.confirm()
        let task = ((try? context.fetch(FetchDescriptor<DONNATask>())) ?? []).first
        XCTAssertEqual(task?.title, "Milch kaufen")
        XCTAssertNil(task?.dueDate)
    }
}
