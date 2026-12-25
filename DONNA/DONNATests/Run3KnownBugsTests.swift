import XCTest
import SwiftData
@testable import DONNA

// Run 3 (docs/usertests/run-3.md): what the four simulated weeks found, kept as tests.
// Not fixed on purpose (findings-first): each test states the wished behaviour and is wrapped
// in XCTExpectFailure with the finding ID. When a fix lands, the expected failure turns into an
// unexpected pass and the wrapper has to go.
// Clock: Monday 4.1.2027, as in PersonaRun3Tests. No Gemini.

@MainActor
final class Run3KnownBugsTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var defaults: UserDefaults!
    private let cal = Calendar.current
    private var now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 20, minute: 50))!
    private var handler: CommandHandler { CommandHandler(modelContext: context, now: { [now] in now }) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func chat() -> InteractionOrchestrator {
        InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { [now] in now })
    }
    private func at(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: now)!)!
    }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        defaults = UserDefaults(suiteName: "run3bugs-\(UUID().uuidString)")
        DONNAUndoManager.shared.clear()
        AppRouter.shared.subject = nil
        try XCTSkipIf(ModelNetworkGate.isOpen, "eval run: these tests must never reach Gemini")
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7)))
    }

    private func routine(_ title: String, hour: Int, minutes: Int, category: RoutineCategory, from offset: Int = 0) {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: title, frequency: .daily, preferredTimeOfDay: at(0, hour), durationMinutes: minutes,
            category: category, startDate: at(offset, 0))))
        DONNAUndoManager.shared.clear()
    }

    // MARK: - R3-01: the routine hint counts missed days

    /// Ben's return: „„Lesen“ ist an 18 Tagen offen geblieben.“ Missed routines are never counted
    /// (EveningRecap, WeekGoal, DayAdvisor: judge the plan, not what was not done).
    func testR3_01_ForgottenRoutineHintDoesNotCountMissedDays() {
        // Created six days ago; the app start extends the occurrences every day.
        let today = now
        now = at(-6, 8)
        routine("Lesen", hour: 9, minutes: 30, category: .custom)
        for day in -5...0 {
            now = cal.date(byAdding: .day, value: day, to: today)!
            _ = handler.execute(.extendRoutineOccurrences)
        }
        now = today
        XCTAssertGreaterThanOrEqual(all(RoutineOccurrence.self).filter { $0.scheduledDate < at(-1, 0) }.count, 3, "setup: older open days exist")
        ProactiveMonitor(now: { [now] in now }, defaults: defaults).run(modelContext: context)
        let hints = all(ChatMessage.self).map(\.content).filter { $0.contains("Lesen") }
        XCTAssertFalse(hints.isEmpty, "setup: a hint about Lesen was posted")
        XCTExpectFailure("R3-01: the hint names the number of missed days") {
            XCTAssertFalse(hints.contains { $0.range(of: #"an \d+ Tagen"#, options: .regularExpression) != nil }, hints.joined(separator: " | "))
        }
    }

    // MARK: - R3-02: „nächste Woche“ is read as this week and lands in the title

    func testR3_02_NextWeekTuesdayIsNextWeek() async {
        let chat = chat()
        await chat.process(userInput: "zahnarzt am dienstag nächste woche 16:30")
        XCTAssertEqual(chat.phase, .awaitingConsent)
        chat.confirm()
        let event = all(CalendarEvent.self).first
        XCTAssertNotNil(event, "setup: one event was proposed and entered")
        let wanted = cal.date(from: DateComponents(year: 2027, month: 1, day: 12))!
        XCTExpectFailure("R3-02: Tuesday next week becomes tomorrow (5.1.) and „Nächste Woche“ is part of the title") {
            XCTAssertTrue(cal.isDate(event?.startTime ?? .distantPast, inSameDayAs: wanted), "\(String(describing: event?.startTime))")
            XCTAssertEqual(event?.title, "Zahnarzt")
        }
    }

    // MARK: - R3-03: „lösch das laufen heute“ offers to delete the whole routine

    func testR3_03_DeletingTodayDoesNotDeleteTheRoutine() async {
        routine("Laufen", hour: 21, minutes: 30, category: .sport)
        let chat = chat()
        await chat.process(userInput: "lösch das laufen heute")
        XCTAssertEqual(chat.phase, .awaitingConsent, "setup: a card was shown")
        let card = chat.currentProposal ?? ""
        XCTExpectFailure("R3-03: the card offers „Routine „Laufen“ mit ihrem Verlauf löschen?“") {
            XCTAssertFalse(card.contains("Verlauf löschen"), card)
        }
        chat.confirm()
        XCTExpectFailure("R3-03: after yes the routine and its history are gone (undo exists)") {
            XCTAssertEqual(all(Routine.self).count, 1)
        }
    }

    // MARK: - R3-04: „das lernen heute auf 15 uhr schieben“ names the block „Lernen Schieben“

    func testR3_04_MovingLearningKeepsItsTitle() async {
        now = at(0, 14, 5)
        routine("Lernen", hour: 14, minutes: 120, category: .learning)
        let chat = chat()
        await chat.process(userInput: "kannst du das lernen heute auf 15 uhr schieben")
        XCTAssertEqual(chat.phase, .awaitingConsent, "setup: a card was shown")
        let card = chat.currentProposal ?? ""
        XCTExpectFailure("R3-04: the verb ends up in the title") {
            XCTAssertFalse(card.contains("Schieben"), card)
        }
    }

    // MARK: - R3-05: a briefing at 13:00 still says „Guten Morgen“ and starts with a past event

    func testR3_05_LateBriefingLeavesOutWhatIsOver() {
        now = at(0, 13)
        _ = handler.execute(.createEvent(title: "Vorlesung", start: at(0, 10), end: at(0, 12), locked: false, notes: nil))
        _ = handler.execute(.createEvent(title: "Tutorium", start: at(0, 16), end: at(0, 17), locked: false, notes: nil))
        let text = ProactiveMonitor(now: { [now] in now }, defaults: defaults)
            .buildMorningBriefingText(modelContext: context, referenceDate: now)
        XCTAssertTrue(text.contains("Tutorium"), text)
        XCTExpectFailure("R3-05: „zuerst Vorlesung um 10:00“ at 13:00") {
            XCTAssertFalse(text.contains("Vorlesung"), text)
        }
    }
}
