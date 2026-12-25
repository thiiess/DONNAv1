import XCTest
import SwiftData
@testable import DONNA

// Before the alpha: a short check with real Gemini (25.12.2026). Report: docs/usertests/before-alpha.md.
//
// Only sentences the device hands to the model. Without TEST_RUNNER_ALPHA_REAL=1 and
// TEST_RUNNER_DONNA_EVAL=1 nothing leaves the Mac: the run only shows which sentences would
// reach the model. With both, Run2NetworkGuard lets at most 8 requests through (retries and
// fallbacks included), at least 20 s apart, and stops at the first daily-limit answer.
// Fictional data only. Transcript: TEST_RUNNER_ALPHA_LOG=/path/file.log.

@MainActor
final class AlphaGeminiCheckTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private static let testNow = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: Date())!
    private var handler: CommandHandler { CommandHandler(modelContext: context, now: { Self.testNow }) }
    private var log: [String] = []

    private func at(_ offset: Int, _ hour: Int) -> Date {
        cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: offset, to: Self.testNow)!)!
    }

    override class func setUp() {
        super.setUp()
        Run2NetworkGuard.install(true)
        Run2NetworkGuard.allowReal = ProcessInfo.processInfo.environment["ALPHA_REAL"] == "1" && ModelNetworkGate.isOpen
    }
    override class func tearDown() {
        Run2NetworkGuard.install(false)
        super.tearDown()
    }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
        AppRouter.shared.subject = nil
        let guarded = await Run2NetworkGuard.works()
        try XCTSkipUnless(guarded, "network guard not active: a real Gemini request could leave the Mac")
    }

    private func messages() -> [ChatMessage] {
        (try? context.fetch(FetchDescriptor<ChatMessage>(sortBy: [SortDescriptor(\.timestamp)]))) ?? []
    }

    private func describe(_ chat: InteractionOrchestrator) -> String {
        var out: String
        switch chat.phase {
        case .awaitingConsent: out = "KARTE: " + (chat.currentProposal ?? "–") + (chat.proposalWarning.map { " ⚠︎ \($0)" } ?? "")
        case .clarifying:      out = "FRAGE: " + (chat.currentClarification ?? "–")
        case .blocked:         out = "BLOCKIERT: " + (chat.currentExplanation ?? "–")
        default:               out = chat.lastAssistantMessage ?? chat.lastError ?? "(keine Antwort)"
        }
        if !chat.quickReplies.isEmpty { out += "  ⟨Knöpfe: \(chat.quickReplies.joined(separator: " | "))⟩" }
        if let json = chat.pendingProposalJSON { out += "\n      DATEN: \(json)" }
        return out
    }

    func testShortCheckWithRealGemini() async throws {
        // A fictional student: sleep 23–7, a learning routine, an exam next week.
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7)))
        _ = handler.execute(.createEvent(title: "Klausur Statistik", start: at(9, 10), end: at(9, 12), locked: false, notes: nil))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: at(0, 15), durationMinutes: 90, category: .learning, startDate: at(0, 0))))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Gym", frequency: .weekly, preferredTimeOfDay: at(0, 18), durationMinutes: 60, category: .sport, startDate: at(0, 0))))
        DONNAUndoManager.shared.clear()

        let sentences = [
            "morgen 10 uhr zahnarzt, bis freitag muss die hausarbeit fertig sein, am wochenende will ich wieder laufen gehen und erinner mich dass ich milch kaufen muss",
            "bin krank, heute geht nichts",
            "ich brauch einen tag pause",
            "nächste woche hab ich drei klausuren: mathe am dienstag, bio am donnerstag und englisch am freitag. kannst du mir die woche davor so planen dass ich genug lerne?",
            "ich will irgendwie mehr aus meinen abenden machen",
        ]
        for text in sentences {
            guard Run2NetworkGuard.forwarded < Run2NetworkGuard.cap, !Run2NetworkGuard.dailyLimitHit else {
                log.append("› \(text)\n   nicht gesendet: \(Run2NetworkGuard.dailyLimitHit ? "Tageslimit erreicht" : "Budget verbraucht") → nicht getestet")
                continue
            }
            if Run2NetworkGuard.allowReal, Run2NetworkGuard.forwarded > 0 { try await Swift.Task.sleep(for: .seconds(21)) }
            let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
            let stoppedBefore = Run2NetworkGuard.stopped, sentBefore = Run2NetworkGuard.forwarded, linesBefore = Run2Log.lines.count
            let started = Date()
            _ = handler.execute(.postUserMessage(content: text, isLocalOnly: chat.staysLocal(text)))
            let history = Array(messages().filter { $0.tabRaw == nil }.dropLast().suffix(30))
            await chat.process(userInput: text, conversationHistory: history)
            let seconds = Date().timeIntervalSince(started)
            let real = Run2NetworkGuard.forwarded - sentBefore
            let reached = Run2NetworkGuard.stopped > stoppedBefore || real > 0
            log.append("› \(text)")
            log.append("   \(real > 0 ? "echt, \(real) Anfrage(n), \(String(format: "%.1f", seconds)) s" : reached ? "ginge ans Modell (gesperrt)" : "auf dem Gerät beantwortet")")
            log += Run2Log.lines.dropFirst(linesBefore).map { "   " + $0.trimmingCharacters(in: .whitespaces) }
            log.append("   → \(describe(chat))")
            if chat.phase == .awaitingConsent { chat.reject() }
        }
        log.append("(echte Anfragen gesamt: \(Run2NetworkGuard.forwarded)/\(Run2NetworkGuard.cap), Tageslimit: \(Run2NetworkGuard.dailyLimitHit))")
        let path = ProcessInfo.processInfo.environment["ALPHA_LOG"] ?? (NSTemporaryDirectory() + "alpha-gemini.log")
        try? (log.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        XCTAssertLessThanOrEqual(Run2NetworkGuard.forwarded, Run2NetworkGuard.cap)
    }
}

/// Found by the check above: a vague wish became a routine called „Irgendwie aus meinen abenden“.
@MainActor
final class VagueWishTests: XCTestCase {
    func testAVagueWishIsNoRoutineAndGoesToTheModel() {
        for text in [
            "ich will irgendwie mehr aus meinen abenden machen",
            "ich möchte mehr aus meinem wochenende machen",
            "ich würde gerne regelmäßig etwas neues ausprobieren",
            "ich möchte öfter irgendwas für mich tun",
        ] { XCTAssertNil(RoutineSetup.wish(in: text), text) }
    }

    func testRealWishesStayWishes() {
        XCTAssertEqual(RoutineSetup.wish(in: "ich will öfter lesen")?.title, "Lesen")
        XCTAssertEqual(RoutineSetup.wish(in: "ich möchte wieder mehr klavier spielen")?.title, "Klavier spielen")
        XCTAssertEqual(RoutineSetup.wish(in: "ich möchte regelmäßig meine oma anrufen")?.title, "Meine oma anrufen")
        // A kind without a name still asks which one.
        XCTAssertEqual(RoutineSetup.wish(in: "ich will irgendwie mehr sport machen")?.category, .sport)
    }
}
