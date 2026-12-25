import XCTest
import SwiftData
@testable import DONNA

// Fixes after simulated user test run 1 (docs/usertests/run-1.md), before run 2.
// Progress and results: docs/usertests/before-run-2.md.

@MainActor
final class BeforeRun2Tests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private var handler: CommandHandler { CommandHandler(modelContext: context) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }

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

    // MARK: - Phase 1: R1-22, no test reaches Gemini without DONNA_EVAL

    func testR1_22_GateStopsEveryModelRequestInTests() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["DONNA_EVAL"] != nil, "eval run: the gate is meant to be open")
        XCTAssertFalse(ModelNetworkGate.isOpen)
        let before = ModelNetworkGate.blocked
        do {
            _ = try await GeminiModel().answer(ModelRequest(system: "-", user: "-", schema: [:]))
            XCTFail("a request left the app")
        } catch AssistantError.apiError(let code, _) {
            XCTAssertEqual(code, 400)
        }
        do {
            _ = try await ExternalResearchClient().research(query: "-")
            XCTFail("a research request left the app")
        } catch AssistantError.apiError(let code, _) {
            XCTAssertEqual(code, 400)
        }
        XCTAssertEqual(ModelNetworkGate.blocked, before + 2)
    }

    func testR1_22_ChatStillAnswersWhenTheModelIsBlocked() async throws {
        try XCTSkipIf(ModelNetworkGate.isOpen)
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        let before = ModelNetworkGate.blocked
        await chat.process(userInput: "erzähl mir was über das wetter auf dem mars")
        XCTAssertGreaterThan(ModelNetworkGate.blocked, before, "a free sentence goes to the model, and the gate must stop it")
        XCTAssertNotEqual(chat.phase, .awaitingConsent)
    }

    // MARK: - Helpers for dates

    /// Today + n days at the given time.
    private func day(_ offset: Int, _ hour: Int = 0, _ minute: Int = 0, from base: Date = Date()) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: base)!)!
    }
    /// The next given weekday (1 = Sunday) strictly after `base`, as DayWords counts it.
    private func next(_ weekday: Int, after base: Date = Date()) -> Date {
        (1...7).map { day($0, from: base) }.first { cal.component(.weekday, from: $0) == weekday }!
    }
    /// A Thursday 9:00 at least a week ahead: a fixed „now" for sentences with weekdays.
    private var thursday: Date { day(0, 9, from: next(5, after: day(7))) }
    /// How a hurried user writes the weekday of `date`.
    private func short(_ date: Date) -> String {
        ["am so", "mo", "di", "mi", "do", "fr", "sa"][cal.component(.weekday, from: date) - 1]
    }
    private func task(_ reading: TaskTalk.Reading?) -> [String: Any]? {
        guard case .task(_, let json)? = reading else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    }

    // MARK: - Phase 2: R1-01, „nächste Woche" is a question only when asked

    func testR1_01_WeekNamedInPassingIsNoOverview() {
        for text in ["irgendwann nächste woche steuer", "aufgabe steuer nächste woche", "nächste woche", "nächste woche noch auto waschen",
                     "ich muss nächste woche die steuer machen", "kommende woche geschenk für oma besorgen"] {
            XCTAssertNil(OverviewAnswers.detect(text), text)
        }
        for text in ["was steht nächste woche an", "Was steht diese Woche an?", "wie sieht meine woche aus", "zeig mir die nächste woche",
                     "was hab ich nächste woche", "wochenübersicht", "meine woche?", "und nächste woche, was ist da los?"] {
            XCTAssertEqual(OverviewAnswers.detect(text), .week, text)
        }
    }

    func testR1_01_WeekTasksAreReadOnTheDevice() {
        let now = thursday
        let nextWeek = TaskWindow.nextWeek(from: now), thisWeek = TaskWindow.thisWeek(from: now)
        let expected: [(String, String, String)] = [
            // From the report …
            ("irgendwann nächste woche steuer", "Steuer", "nextWeek"),
            ("aufgabe steuer nächste woche", "Steuer", "nextWeek"),
            // … and five phrasings that are not in it.
            ("nächste woche noch auto waschen", "Auto waschen", "nextWeek"),
            ("irgendwann diese woche fenster putzen", "Fenster putzen", "thisWeek"),
            ("ich muss nächste woche die steuer machen", "Steuer machen", "nextWeek"),
            ("kommende woche geschenk für oma besorgen", "Geschenk für oma besorgen", "nextWeek"),
            ("bis ende der woche bewerbung schreiben", "Bewerbung schreiben", "thisWeek"),
        ]
        for (text, title, within) in expected {
            let data = task(TaskTalk.read(text, now: now))
            XCTAssertEqual(data?["title"] as? String, title, text)
            XCTAssertEqual(data?["within"] as? String, within, text)
            let end = within == "nextWeek" ? nextWeek.end : thisWeek.end
            XCTAssertEqual(data?["dueDate"] as? String, DateFormatter.isoDate.string(from: end), text)
        }
        // Not a week task: questions, days, times, rhythms, sentences about oneself.
        for text in ["was steht nächste woche an", "nächste woche dienstag zahnarzt", "nächste woche 10 uhr friseur", "jede woche sport",
                     "nächste woche bin ich krank", "verschieb das training auf nächste woche", "nächste woche keine zeit"] {
            XCTAssertNil(task(TaskTalk.read(text, now: now)), text)
        }
        XCTAssertEqual(TaskTalk.read("nächste woche", now: now), .askWhat(week: "nächste woche"))
        if case .task(let text, _)? = TaskTalk.read("irgendwann nächste woche steuer", now: now) {
            XCTAssertTrue(text.hasPrefix("Aufgabe „Steuer“ für nächste Woche, Zeit bis Sonntag"), text)
        } else { XCTFail("no card") }
    }

    func testR1_01_SabinesSentencesBecomeATaskInTheChat() async {
        for text in ["irgendwann nächste woche steuer", "aufgabe steuer nächste woche"] {
            let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
            let before = ModelNetworkGate.blocked
            await chat.process(userInput: text)
            XCTAssertEqual(chat.phase, .awaitingConsent, text)
            XCTAssertEqual(ModelNetworkGate.blocked, before, "read on the device: \(text)")
            chat.confirm()
        }
        let tasks = all(DONNATask.self)
        XCTAssertEqual(tasks.map(\.title), ["Steuer", "Steuer"])
        let window = TaskWindow.nextWeek()
        for t in tasks {
            XCTAssertTrue(t.isWindow)
            XCTAssertEqual(t.windowStart.map { cal.startOfDay(for: $0) }, window.start)
            XCTAssertEqual(t.dueDate.map { cal.startOfDay(for: $0) }, window.end)
        }
    }

    func testR1_01_OnlyNextWeekAsksWhatAboutIt() async {
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await chat.process(userInput: "nächste woche")
        XCTAssertEqual(chat.phase, .clarifying)
        XCTAssertEqual(chat.quickReplies, ["Was steht nächste Woche an?"])
        await chat.process(userInput: "steuer")
        XCTAssertEqual(chat.phase, .awaitingConsent)
        XCTAssertTrue(chat.currentProposal?.contains("„Steuer“ für nächste Woche") == true, chat.currentProposal ?? "")
        // The button is a real question.
        let other = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await other.process(userInput: "nächste woche")
        await other.process(userInput: "Was steht nächste Woche an?")
        XCTAssertEqual(other.phase, .idle)
        XCTAssertTrue(other.lastAssistantMessage?.contains("sieben Tage") == true, other.lastAssistantMessage ?? "")
    }

    func testR1_01_EditingTheDayOfAWeekTaskKeepsTheDay() throws {
        guard case .task(_, let json)? = TaskTalk.read("irgendwann nächste woche steuer") else { return XCTFail() }
        var draft = try XCTUnwrap(ProposalDraft(json: json))
        draft.date = day(1)
        let out = try XCTUnwrap(draft.json())
        XCTAssertFalse(out.contains("within"), "a picked day replaces the week")
        XCTAssertTrue(ProposalDraft(json: json)?.json()?.contains("within") == true, "untouched, the week stays")
    }

    // MARK: - Phase 2: short weekdays

    func testShortWeekdays() {
        let now = thursday
        let cases: [(String, Int)] = [
            ("zahnarzt mi 8:30", 4), ("elternabend do 19uhr", 5), ("fr 15-20", 6),
            // Five that are not in the report.
            ("di 9 uhr friseur", 3), ("fr 10:30 physio", 6), ("am so 15 uhr kaffee bei oma", 1), ("sa 8-14 schicht", 7), ("so 10-16 flohmarkt", 1),
            ("nächsten mo zum amt", 2),
        ]
        for (text, weekday) in cases {
            XCTAssertEqual(DayWords.single(in: text, now: now), cal.startOfDay(for: next(weekday, after: now)), text)
        }
        // „so" as an ordinary word, and words that only contain a short name.
        for text in ["so um 15 uhr", "mach das so", "ich bin so müde", "bis so 18 uhr", "für so 2 stunden", "so 15-20 minuten zu spät",
                     "das ist doch so", "die mitte", "fröhlich", "domino", "sag mal", "dir"] {
            XCTAssertTrue(DayWords.hits(in: text, now: now).isEmpty, text)
        }
        // Long names and „morgen" still count once.
        XCTAssertEqual(DayWords.hits(in: "mittwoch", now: now).count, 1)
        XCTAssertEqual(DayWords.single(in: "morgen", now: now), cal.startOfDay(for: day(1, from: now)))
        // Changing an entry reads them too, and „früher" is no Friday.
        XCTAssertEqual(EntryChange.parse("verschieb den auf fr 15 uhr", entryStart: now, now: now)?.day, cal.startOfDay(for: next(6, after: now)))
        XCTAssertEqual(EntryChange.parse("eine stunde früher", entryStart: now, now: now)?.shiftMinutes, -60)
    }

    // MARK: - Phase 2: R1-03, „keine Schicht am Donnerstag, dafür Freitag"

    @discardableResult
    private func event(_ title: String, _ start: Date, hours: Int = 4) -> CalendarEvent? {
        _ = handler.execute(.createEvent(title: title, start: start, end: start.addingTimeInterval(TimeInterval(hours * 3600)), locked: false, notes: nil))
        return all(CalendarEvent.self).max { $0.createdAt < $1.createdAt }
    }
    private func card(_ reading: SwapTalk.Reading?) -> (text: String, data: [String: Any])? {
        guard case .card(let text, let json)? = reading, let data = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return nil }
        return (text, data)
    }

    func testR1_03_ShiftMovesToTheOtherDay() throws {
        let now = thursday
        let shift = try XCTUnwrap(event("Schicht", day(0, 18, from: now)))
        let found = try XCTUnwrap(card(SwapTalk.read("hab do doch keine schicht, dafür fr 15-20", modelContext: context, now: now)))
        XCTAssertEqual(found.data["type"] as? String, "updateEvent")
        XCTAssertEqual(found.data["eventID"] as? String, shift.id.uuidString)
        XCTAssertEqual(found.data["date"] as? String, DateFormatter.isoDate.string(from: day(1, from: now)))
        XCTAssertEqual(found.data["startHour"] as? Int, 15)
        XCTAssertEqual(found.data["endHour"] as? Int, 20)
        XCTAssertTrue(found.text.contains("Donnerstag, 18:00 Uhr auf Freitag"), found.text)
    }

    func testR1_03_FivePhrasingsNotInTheReport() throws {
        let now = thursday
        let cases: [(sentence: String, title: String, from: Date, toDay: Int, toHour: Int)] = [
            ("kann mi doch nicht zum training, dafür do 18-20", "Training", next(4, after: now), 7, 18),
            ("hab sa keine schicht, stattdessen so 10-16", "Schicht", next(7, after: now), 3, 10),
            ("morgen kein training, dafür übermorgen 18 uhr", "Training", day(1, 17, from: now), 2, 18),
            ("das meeting fällt fr aus, dafür mo 9-10", "Meeting", day(1, 11, from: now), 4, 9),
            ("keine schicht am do, aber am sa 8-14", "Schicht", day(0, 17, from: now), 2, 8),
        ]
        for c in cases {
            for e in all(CalendarEvent.self) { context.delete(e) }
            let start = cal.component(.hour, from: c.from) == 0 ? day(0, 17, from: c.from) : c.from
            let moved = try XCTUnwrap(event(c.title, start, hours: 2))
            let found = card(SwapTalk.read(c.sentence, modelContext: context, now: now))
            XCTAssertEqual(found?.data["eventID"] as? String, moved.id.uuidString, c.sentence)
            XCTAssertEqual(found?.data["date"] as? String, DateFormatter.isoDate.string(from: day(c.toDay, from: now)), c.sentence)
            XCTAssertEqual(found?.data["startHour"] as? Int, c.toHour, c.sentence)
        }
    }

    func testR1_03_SeveralShiftsAskWhichOne() throws {
        let now = thursday
        event("Schicht", day(0, 8, from: now))
        let late = try XCTUnwrap(event("Schicht", day(0, 17, from: now)))
        guard case .ask(let question, let options, let pending)? = SwapTalk.read("hab do doch keine schicht, dafür fr 15-20", modelContext: context, now: now) else {
            return XCTFail("should ask")
        }
        XCTAssertEqual(question, "Welche „Schicht“ meinst du?")
        XCTAssertEqual(options, ["Donnerstag 08:00", "Donnerstag 17:00"])
        let picked = try XCTUnwrap(card(SwapTalk.resolve("Donnerstag 17:00", pending: pending, modelContext: context, now: now)))
        XCTAssertEqual(picked.data["eventID"] as? String, late.id.uuidString)
        XCTAssertEqual(card(SwapTalk.resolve("die um 17", pending: pending, modelContext: context, now: now))?.data["eventID"] as? String, late.id.uuidString)
        XCTAssertNil(SwapTalk.resolve("egal", pending: pending, modelContext: context, now: now))
    }

    func testR1_03_NoShiftSaysSoAndOffersTheNewOne() throws {
        let now = thursday
        let found = try XCTUnwrap(card(SwapTalk.read("hab do doch keine schicht, dafür fr 15-20", modelContext: context, now: now)))
        XCTAssertTrue(found.text.hasPrefix("Eine „Schicht“ am Donnerstag finde ich nicht. Neu eintragen?"), found.text)
        XCTAssertEqual(found.data["type"] as? String, "createEvent")
        XCTAssertEqual(found.data["startHour"] as? Int, 15)
        XCTAssertEqual(found.data["endHour"] as? Int, 20)
        // A day without a time: DONNA asks for it instead of refusing.
        guard case .say(let text)? = SwapTalk.read("hab do doch keine schicht, dafür fr", modelContext: context, now: now) else { return XCTFail() }
        XCTAssertEqual(text, "Eine „Schicht“ am Donnerstag finde ich nicht. Sag mir Tag und Uhrzeit, dann trage ich sie neu ein.")
    }

    func testR1_03_TheChatMovesItWithOneCard() async throws {
        // Real clock: the shift is tomorrow, the new time the day after.
        let shift = try XCTUnwrap(event("Schicht", day(1, 18)))
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        let before = ModelNetworkGate.blocked
        await chat.process(userInput: "hab \(short(day(1))) doch keine schicht, dafür \(short(day(2))) 15-20")
        XCTAssertEqual(ModelNetworkGate.blocked, before, "read on the device")
        XCTAssertEqual(chat.phase, .awaitingConsent, chat.lastAssistantMessage ?? "")
        chat.confirm()
        XCTAssertEqual(all(CalendarEvent.self).count, 1)
        XCTAssertEqual(shift.startTime, day(2, 15))
        XCTAssertEqual(shift.endTime, day(2, 20))
    }

    // MARK: - Phase 3: R1-06, taking back by talking

    func testR1_06_TakeBackPhrasings() {
        // The report's „doch nicht", the brief's two, and five more that are in neither.
        for text in ["doch nicht", "mach das rückgängig", "nimm das zurück",
                     "ach doch nicht", "Nee, doch lieber nicht.", "bitte rückgängig machen", "nimm das wieder zurück", "das zurücknehmen bitte"] {
            XCTAssertTrue(UndoTalk.isTakeBack(text), text)
        }
        for text in ["wie mache ich das rückgängig?", "mach das nicht rückgängig", "ich kann doch nicht morgen um 10 zum zahnarzt kommen",
                     "hab do doch keine schicht", "nimm den zahnarzt zurück auf freitag und trag mir dann noch den friseur ein bitte"] {
            XCTAssertFalse(UndoTalk.isTakeBack(text), text)
        }
        XCTAssertTrue(AppHelpAnswers.answer(.undo).contains("doch nicht"))
    }

    private func dentist() throws -> CalendarEvent {
        let e = try XCTUnwrap(event("Zahnarzt", day(1, 10), hours: 1))
        DONNAUndoManager.shared.clear()
        return e
    }

    func testR1_06_DochNichtNamesTheChangeAndAsksOnce() async throws {
        let dentist = try dentist()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await chat.process(userInput: "verschieb den zahnarzt auf übermorgen")
        chat.confirm()
        XCTAssertEqual(dentist.startTime, day(2, 10))
        let before = ModelNetworkGate.blocked
        await chat.process(userInput: "doch nicht")
        XCTAssertEqual(ModelNetworkGate.blocked, before, "read on the device")
        XCTAssertEqual(chat.phase, .awaitingConsent)
        XCTAssertEqual(chat.currentProposal, "Zurücknehmen: Termin „Zahnarzt“ geändert? Dann ist es wieder wie vorher.")
        XCTAssertEqual(dentist.startTime, day(2, 10), "nothing happens before the yes")
        XCTAssertNil(chat.makeProposalDraft(), "no „Ändern“ on this card")
        await chat.answerProposal("ja")
        XCTAssertEqual(dentist.startTime, day(1, 10))
        XCTAssertEqual(chat.phase, .idle)
        let last = all(ChatMessage.self).max { $0.timestamp < $1.timestamp }
        XCTAssertEqual(last?.content, "Zurückgenommen: Termin „Zahnarzt“ geändert. Es ist wieder wie vorher.")
        XCTAssertEqual(last?.isLocalOnly, true, "names an entry")
    }

    func testR1_06_DochNichtWithAnOpenCardRejectsIt() async throws {
        let dentist = try dentist()
        for text in ["doch nicht", "mach das rückgängig"] {
            let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
            await chat.process(userInput: "verschieb den zahnarzt auf übermorgen")
            XCTAssertEqual(chat.phase, .awaitingConsent)
            await chat.answerProposal(text)
            XCTAssertEqual(chat.phase, .idle, text)
            XCTAssertEqual(dentist.startTime, day(1, 10), text)
            XCTAssertFalse(DONNAUndoManager.shared.canUndo, "nothing was done, nothing to undo")
        }
    }

    func testR1_06_NothingToTakeBack() async {
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await chat.process(userInput: "mach das rückgängig")
        XCTAssertEqual(chat.phase, .idle)
        XCTAssertEqual(chat.lastAssistantMessage, "Da gibt es gerade nichts zurückzunehmen. Alles bleibt, wie es ist.")
    }

    func testR1_06_OnlyTheNamedChangeIsTakenBack() async throws {
        let dentist = try dentist()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await chat.process(userInput: "verschieb den zahnarzt auf übermorgen")
        chat.confirm()
        await chat.process(userInput: "doch nicht")
        // Meanwhile something else changes (another device, the editor).
        let other = try XCTUnwrap(event("Friseur", day(3, 9), hours: 1))
        chat.confirm()
        XCTAssertEqual(dentist.startTime, day(2, 10), "the card named the dentist, the friseur came after it")
        XCTAssertTrue(all(CalendarEvent.self).contains { $0.id == other.id })
        XCTAssertTrue(all(ChatMessage.self).max { $0.timestamp < $1.timestamp }?.content.hasPrefix("Inzwischen") == true)
        // Turning the card down changes nothing either.
        await chat.process(userInput: "doch nicht")
        chat.reject()
        XCTAssertTrue(all(CalendarEvent.self).contains { $0.id == other.id })
    }

    // MARK: - Phase 3: R1-05, overlaps when moving

    private func routine(_ title: String, hour: Int, minutes: Int, category: RoutineCategory) {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: title, frequency: .daily, preferredTimeOfDay: day(0, hour), durationMinutes: minutes, category: category, startDate: day(0))))
        DONNAUndoManager.shared.clear()
    }

    func testR1_05_MovingLearningOntoTomorrowsLearningSaysSo() async throws {
        // Today's entry must still be ahead (chat steps run on the real clock).
        let h = cal.component(.hour, from: Date()) + 1
        try XCTSkipIf(h > 19, "too late in the day for today's entry")
        routine("Lernen", hour: h, minutes: 60, category: .learning)
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await chat.process(userInput: "verschieb das lernen auf morgen")
        XCTAssertEqual(chat.phase, .awaitingConsent)
        // Before run 3 (A2): said plainly, with a time that is really free that day.
        let text = chat.currentProposal ?? ""
        XCTAssertTrue(text.hasPrefix("Morgen lernst du schon um \(String(format: "%02d", h)):00. Den Block von heute zusätzlich um "), text)
        XCTAssertNil(chat.proposalWarning)
        chat.confirm()
        let tomorrow = all(RoutineOccurrence.self).filter { cal.isDate($0.scheduledDate, inSameDayAs: day(1)) }.map(\.scheduledDate).sorted()
        XCTAssertEqual(tomorrow.count, 2)
        XCTAssertGreaterThanOrEqual(abs(tomorrow[1].timeIntervalSince(tomorrow[0])), 3600, "no overlap")
        XCTAssertEqual(DONNAUndoManager.shared.actionLabel, "„Lernen“ verschoben", "R1-21: one day, not the routine")
    }

    func testR1_05_MovingAnAppointmentOntoARoutine() async throws {
        routine("Gym", hour: 15, minutes: 60, category: .sport)
        try dentist()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await chat.process(userInput: "verschieb den zahnarzt auf morgen 15 uhr")
        XCTAssertEqual(chat.proposalWarning, "Überschneidet sich mit „Gym“ (15:00–16:00).")
        XCTAssertEqual(chat.freeStart, day(1, 16))
        chat.useFreeStart()
        XCTAssertNil(chat.proposalWarning)
        XCTAssertTrue(chat.currentProposal?.contains("16:00 bis 17:00") == true, chat.currentProposal ?? "")
        // Onto another appointment, as before.
        let other = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        event("Friseur", day(2, 10), hours: 1)
        await other.process(userInput: "verschieb den zahnarzt auf übermorgen")
        XCTAssertEqual(other.proposalWarning, "Überschneidet sich mit „Friseur“ (10:00–11:00).")
        XCTAssertEqual(other.freeStart, day(2, 11))
    }

    func testR1_05_FreeMoveHasNoWarning() async throws {
        routine("Lernen", hour: 15, minutes: 120, category: .learning)
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await chat.process(userInput: "lernen heute eine stunde später")
        guard chat.phase == .awaitingConsent else { return }   // only when today's entry is still ahead
        XCTAssertNil(chat.proposalWarning, chat.currentProposal ?? "")
        XCTAssertNil(chat.freeStart)
    }

    // MARK: - Phase 4: small decisions

    func testR1_17_BriefingIsOnForNewUsersOnly() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "BeforeRun2Tests.briefing"))
        defer { defaults.removePersistentDomain(forName: "BeforeRun2Tests.briefing") }
        let key = NotificationSettings.briefingEnabledKey
        func fresh(_ setup: (UserDefaults) -> Void) -> Bool {
            defaults.removePersistentDomain(forName: "BeforeRun2Tests.briefing")
            setup(defaults)
            BriefingDefault.settle(defaults: defaults)
            return defaults.bool(forKey: key)
        }
        XCTAssertTrue(fresh { _ in }, "new install")
        XCTAssertFalse(fresh { $0.set(true, forKey: BriefingDefault.onboardingKey) }, "set up before: stays as it was (off)")
        XCTAssertFalse(fresh { $0.set(false, forKey: key) }, "switched off: stays off")
        XCTAssertTrue(fresh { $0.set(true, forKey: BriefingDefault.onboardingKey); $0.set(true, forKey: key) }, "switched on: stays on")
        // With it on, the planner adds the morning, at the fallback time if none was picked.
        _ = fresh { _ in }
        XCTAssertEqual(NotificationSettings(defaults: defaults).morning, DateComponents(hour: 7, minute: 30))
    }

    func testR1_02_UnsureAnswerStaysInTheRoutineSetup() async {
        // The report's sentence and five more.
        for text in ["so 2 stunden am tag?", "vielleicht 30 minuten?", "abends?", "so 3 mal die woche?", "um 18 uhr?", "eher jeden zweiten tag?"] {
            XCTAssertFalse(RoutineSetup.isUnrelated(text), text)
        }
        for text in ["was steht heute an?", "wie spät ist es?", "kannst du mir was erklären?", "neuer termin morgen"] {
            XCTAssertTrue(RoutineSetup.isUnrelated(text), text)
        }
        let saved = RoutineSetup.defaults.object(forKey: RoutineSetup.wishesKey)
        defer { RoutineSetup.defaults.set(saved, forKey: RoutineSetup.wishesKey) }
        RoutineSetup.defaults.set(["learning"], forKey: RoutineSetup.wishesKey)
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await chat.process(userInput: RoutineSetup.startLabel)
        await chat.process(userInput: "ich will mehr lernen")
        let before = ModelNetworkGate.blocked
        await chat.process(userInput: "so 2 stunden am tag?")
        XCTAssertEqual(ModelNetworkGate.blocked, before, "stays on the device")
        XCTAssertNotNil(chat.routineSetup, "the conversation goes on")
        XCTAssertTrue([.clarifying, .awaitingConsent].contains(chat.phase), chat.currentClarification ?? chat.lastAssistantMessage ?? "")
    }

    func testR1_07_TomorrowIsAnsweredOnTheDevice() async throws {
        // The report's sentence and five more.
        for text in ["was hab ich morgen", "was steht morgen an", "wie sieht morgen aus?", "hab ich morgen was?", "was ist morgen los", "was muss ich morgen machen"] {
            XCTAssertEqual(OverviewAnswers.detect(text), .tomorrow, text)
        }
        for text in ["morgen 10 uhr vorlesung mathe", "guten morgen", "verschieb das auf morgen", "übermorgen zahnarzt", "was hab ich heute"] {
            XCTAssertNotEqual(OverviewAnswers.detect(text), .tomorrow, text)
        }
        event("Vorlesung", day(1, 10), hours: 2)
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        let before = ModelNetworkGate.blocked
        await chat.process(userInput: "was hab ich morgen")
        XCTAssertEqual(ModelNetworkGate.blocked, before)
        XCTAssertEqual(chat.lastAssistantMessage, "Morgen: Vorlesung um 10:00.")
        XCTAssertTrue(chat.lastReplyIsLocalOnly, "names an entry")
    }

    func testR1_09_WithoutAKeyOneFriendlySentence() {
        let text = AssistantError.missingAPIKey.errorDescription ?? ""
        XCTAssertTrue(text.contains("Einstellungen") && text.contains("„Gemini“"), text)
        XCTAssertTrue(text.contains("was steht heute an"), "says what still works")
        XCTAssertFalse(text.contains("!"))
        XCTAssertFalse(text.dropLast().contains(". "), "one sentence: \(text)")
        XCTAssertTrue(text.hasSuffix("."))
    }

    func testR1_08_DebugLogHasNoContent() {
        let line = GeminiModel.logLine(model: "gemini-3.6-flash", seconds: 15.04, result: "URLError -1001")
        XCTAssertEqual(line, "[DEBUG] Gemini request: model=gemini-3.6-flash duration=15.0s result=URLError -1001")
    }

    func testR1_14_EveningRecapCountsNothing() {
        XCTAssertEqual(EveningRecap(done: [], open: [], later: []).text, "Magst du kurz auf heute schauen?")
    }

    // Replay before run 2: Mira's „so 2 stunden am tag?" must count as daily, and a repeated
    // question first says what was taken.
    func testReplay_MiraPerDayIsDailyAndNoted() async {
        for text in ["so 2 stunden am tag?", "eine stunde pro tag", "30 min am tag", "zweimal am tag", "jeden tag kurz"] {
            var wish = RoutineWish()
            RoutineSetup.read(text, into: &wish)
            XCTAssertEqual(wish.weekdays, Array(1...7), text)
        }
        for text in ["am tag davor fragen", "nachmittags", "so 3 mal die woche"] {
            var wish = RoutineWish()
            RoutineSetup.read(text, into: &wish)
            XCTAssertNotEqual(wish.weekdays, Array(1...7), text)
        }
        let saved = RoutineSetup.defaults.object(forKey: RoutineSetup.wishesKey)
        defer { RoutineSetup.defaults.set(saved, forKey: RoutineSetup.wishesKey) }
        RoutineSetup.defaults.set(["learning"], forKey: RoutineSetup.wishesKey)
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await chat.process(userInput: RoutineSetup.startLabel)
        await chat.process(userInput: "ich will mehr lernen")
        await chat.process(userInput: "nachmittags")
        XCTAssertTrue(chat.currentClarification?.hasPrefix("Notiert: mittags oder nachmittags.") == true, chat.currentClarification ?? "")
        await chat.process(userInput: "so 2 stunden am tag?")
        XCTAssertEqual(chat.routineSetup?.queue.first?.weekdays, Array(1...7))
        XCTAssertEqual(chat.routineSetup?.queue.first?.minutes, 120)
    }
}
