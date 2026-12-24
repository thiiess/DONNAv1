import XCTest
import SwiftData
@testable import DONNA

// Simulated user test, run 1 (everyday life), 24.12.2026. Report: docs/usertests/run-1.md.
//
// The personas' messages were written down before any parsing code was read and were not
// changed afterwards. The tests drive the real chat path (InteractionOrchestrator, as
// ChatView calls it) on an in-memory database and write a transcript.
//
// Gemini: every request to generativelanguage.googleapis.com is stopped by
// `PersonaNetworkGuard` and answered with HTTP 400, so a test run never uses the free quota.
// A step that would have needed the model is logged as „geht an Gemini – nicht getestet".
// Real answers only with TEST_RUNNER_PERSONA_REAL=1 plus TEST_RUNNER_DONNA_EVAL=1 (at most 5 requests, see
// `testRealModelSentences`). Transcript: TEST_RUNNER_PERSONA_LOG=/path/file.log.

// MARK: - Network guard

final class PersonaNetworkGuard: URLProtocol {
    static var blocked = 0
    static var forwarded = 0
    static var allowReal = false
    static let cap = 5
    private static let mark = "persona_forwarded"
    private var forwarding: URLSessionDataTask?

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "generativelanguage.googleapis.com" && property(forKey: mark, in: request) == nil
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        if Self.allowReal, Self.forwarded < Self.cap, let path = request.url?.path, path.contains("generateContent"), !path.contains("persona-guard-check") {
            Self.forwarded += 1
            let copy = (request as NSURLRequest).mutableCopy() as! NSMutableURLRequest
            copy.httpBody = Self.body(of: request)
            URLProtocol.setProperty(true, forKey: Self.mark, in: copy)
            forwarding = URLSession(configuration: .ephemeral).dataTask(with: copy as URLRequest) { [weak self] data, response, error in
                guard let self else { return }
                if let error { self.client?.urlProtocol(self, didFailWithError: error); return }
                if let response { self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed) }
                if let data { self.client?.urlProtocol(self, didLoad: data) }
                self.client?.urlProtocolDidFinishLoading(self)
            }
            forwarding?.resume()
            return
        }
        Self.blocked += 1
        let response = HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"error":"blocked by PersonaTests"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() { forwarding?.cancel() }

    private static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }

    /// URLProtocol.registerClass does not reach sessions with their own configuration
    /// (checked 24.12.2026), so `URLSessionConfiguration.default` hands out the guard.
    static func install(_ on: Bool) {
        guard on != installed,
              let original = class_getClassMethod(URLSessionConfiguration.self, #selector(getter: URLSessionConfiguration.default)),
              let guarded = class_getClassMethod(URLSessionConfiguration.self, #selector(getter: URLSessionConfiguration.personaGuarded)) else { return }
        method_exchangeImplementations(original, guarded)
        installed = on
    }
    private static var installed = false

    /// Asks through GeminiModel itself, the session DONNA really uses, for a model that does
    /// not exist: stopped here if the guard works, otherwise Google answers 404 (no quota).
    static func works() async -> Bool {
        let before = stopped
        _ = try? await GeminiModel(models: ["persona-guard-check"]).answer(ModelRequest(system: "-", turns: [.init(isUser: true, text: "-")], schema: [:]))
        return stopped > before
    }

    /// Requests stopped by the app's own gate (R1-22) or, behind it, by this guard.
    static var stopped: Int { blocked + ModelNetworkGate.blocked }
}

extension URLSessionConfiguration {
    /// After `install(true)` this is the original `default`.
    @objc class var personaGuarded: URLSessionConfiguration {
        let config = self.personaGuarded
        config.protocolClasses = [PersonaNetworkGuard.self] + (config.protocolClasses ?? [])
        return config
    }
}

// MARK: - Transcript

enum PersonaLog {
    static var lines: [String] = []
    static func add(_ line: String) {
        lines.append(line)
        print("PERSONA| " + line)
    }
    static func flush() {
        let path = ProcessInfo.processInfo.environment["PERSONA_LOG"] ?? (NSTemporaryDirectory() + "persona-run1.log")
        try? (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}

// MARK: - Tests

@MainActor
final class PersonaTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    /// Every step runs at the same fixed time, today at 17:10 (when run 2 ran), so the tests pass at
    /// any time of day. TEST_RUNNER_PERSONA_CLOCK=HH:MM picks another time to try.
    static let testNow: Date = {
        let cal = Calendar.current
        let parts = (ProcessInfo.processInfo.environment["PERSONA_CLOCK"] ?? "17:10").split(separator: ":").compactMap { Int($0) }
        return cal.date(bySettingHour: parts.first ?? 17, minute: parts.count > 1 ? parts[1] : 10, second: 0, of: Date())!
    }()
    private var testNow: Date { Self.testNow }
    private var handler: CommandHandler { CommandHandler(modelContext: context, now: { Self.testNow }) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private var savedWishes: Any?

    /// Today at the given time (chat steps run on the real clock; see report, „nicht getestet").
    private func at(_ dayOffset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: dayOffset, to: testNow)!)!
    }
    private func clock(_ hour: Int, _ minute: Int = 0) -> Date { at(0, hour, minute) }

    override class func setUp() {
        super.setUp()
        PersonaNetworkGuard.install(true)
        // Real answers need both flags: DONNA_EVAL opens the app's gate (R1-22), PERSONA_REAL this guard.
        PersonaNetworkGuard.allowReal = ProcessInfo.processInfo.environment["PERSONA_REAL"] == "1" && ModelNetworkGate.isOpen
    }
    override class func tearDown() {
        PersonaNetworkGuard.install(false)
        PersonaLog.flush()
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
        savedWishes = RoutineSetup.defaults.object(forKey: RoutineSetup.wishesKey)
        let guarded = await PersonaNetworkGuard.works()
        try XCTSkipUnless(guarded, "network guard not active: a real Gemini request could leave the Mac")
    }
    override func tearDown() async throws {
        RoutineSetup.defaults.set(savedWishes, forKey: RoutineSetup.wishesKey)
        PersonaLog.flush()
    }

    // MARK: Chat, as ChatView drives it

    struct Step {
        var reply: String
        var reachedModel: Bool
        var asked: Bool
    }
    private var steps = 0
    private var questions = 0

    private func messages() -> [ChatMessage] {
        (try? context.fetch(FetchDescriptor<ChatMessage>(sortBy: [SortDescriptor(\.timestamp)]))) ?? []
    }

    private func describe(_ chat: InteractionOrchestrator) -> String {
        var out: String
        switch chat.phase {
        case .awaitingConsent: out = "KARTE: " + (chat.currentProposal ?? "–") + (chat.proposalWarning.map { " ⚠︎ \($0)" } ?? "") + (chat.proposalNote.map { " [Hinweis: \($0)]" } ?? "")
        case .clarifying:      out = "FRAGE: " + (chat.currentClarification ?? "–")
        case .blocked:         out = "BLOCKIERT: " + (chat.currentExplanation ?? "–")
        default:               out = chat.lastAssistantMessage ?? chat.lastError ?? messages().last(where: { $0.role != .user })?.content ?? "(keine Antwort)"
        }
        if !chat.quickReplies.isEmpty { out += "  ⟨Knöpfe: \(chat.quickReplies.joined(separator: " | "))⟩" }
        return out
    }

    /// Types a message, as ChatView.send does: an open card is answered, otherwise process().
    @discardableResult
    private func say(_ who: String, _ text: String, _ chat: InteractionOrchestrator) async -> Step {
        steps += 1
        let before = PersonaNetworkGuard.stopped
        PersonaLog.add("\(who) › \(text)")
        if chat.phase == .awaitingConsent {
            await chat.answerProposal(text)
        } else {
            let history = Array(messages().filter { $0.tabRaw == nil }.suffix(30))
            _ = handler.execute(.postUserMessage(content: text, isLocalOnly: chat.staysLocal(text)))
            await chat.process(userInput: text, conversationHistory: history)
            persistReply(chat)
        }
        let reached = PersonaNetworkGuard.stopped > before
        let reply = describe(chat)
        let asked = chat.phase == .clarifying
        if asked { questions += 1 }
        PersonaLog.add(reached ? "   DONNA › [geht an Gemini – ohne echten Aufruf nicht getestet] (App zeigt: \(reply))" : "   DONNA › \(reply)")
        return Step(reply: reply, reachedModel: reached, asked: asked)
    }

    private func persistReply(_ chat: InteractionOrchestrator) {
        let content: String
        let type: AIOutputType
        switch chat.phase {
        case .clarifying:      content = chat.currentClarification ?? ""; type = .clarification
        case .awaitingConsent: content = chat.currentProposal ?? ""; type = .proposal
        case .blocked:         content = chat.currentExplanation ?? ""; type = .explanation
        default:               content = chat.lastAssistantMessage ?? chat.lastError ?? ""; type = .interpretation
        }
        guard !content.isEmpty else { return }
        _ = handler.execute(.postAssistantMessage(content: content, outputType: type, isLocalOnly: chat.lastReplyIsLocalOnly))
    }

    /// Taps „Bestätigen" on the card.
    private func tapConfirm(_ who: String, _ chat: InteractionOrchestrator) {
        steps += 1
        chat.confirm()
        PersonaLog.add("\(who) [tippt Bestätigen] → \(messages().last?.content ?? "–") · phase \(chat.phase)")
    }

    /// Taps a button below one of DONNA's messages.
    private func tap(_ who: String, _ label: String, on message: ChatMessage, _ chat: InteractionOrchestrator) async {
        guard let action = HintPayload(message: message)?.actions.first(where: { $0.label == label }) else {
            PersonaLog.add("\(who) [findet Knopf „\(label)“ nicht]")
            return
        }
        PersonaLog.add("\(who) [tippt „\(label)“]")
        if let text = chat.perform(action, on: message) {
            steps -= 1   // the tap is the step, not the text it sends
            await say(who, text, chat)
        }
    }

    private func header(_ title: String) {
        steps = 0
        questions = 0
        PersonaLog.add("")
        PersonaLog.add("=== \(title) — Testlauf \(Date().formatted(date: .abbreviated, time: .shortened)) ===")
    }

    private func dump(_ who: String) {
        let f = Date.FormatStyle(locale: Locale(identifier: "de_DE")).weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        for e in all(CalendarEvent.self).sorted(by: { $0.startTime < $1.startTime }) {
            PersonaLog.add("   DATEN Termin: „\(e.title)“ \(e.startTime.formatted(f)) – \(e.endTime.formatted(f))")
        }
        for t in all(DONNATask.self) {
            PersonaLog.add("   DATEN Aufgabe: „\(t.title)“ fällig \(t.dueDate.map { $0.formatted(f) } ?? "–") status \(t.status)")
        }
        for r in all(Routine.self) {
            let next = r.occurrences.filter { $0.scheduledDate >= cal.startOfDay(for: testNow) }.sorted { $0.scheduledDate < $1.scheduledDate }.prefix(3)
            PersonaLog.add("   DATEN Routine: „\(r.title)“ \(r.frequency) flex=\(r.isFlexible) \(r.durationMinutes) min, nächste: \(next.map { "\($0.scheduledDate.formatted(f)) \($0.status)" }.joined(separator: ", "))")
        }
        PersonaLog.add("   ZÄHLUNG \(who): \(steps) Schritte, \(questions) Rückfragen")
    }

    // MARK: The day around the chat (time injected)

    private func morning(_ who: String, at time: Date) {
        let text = ProactiveMonitor().buildMorningBriefingText(modelContext: context, referenceDate: time)
        PersonaLog.add("\(who) [Morgenbriefing \(time.formatted(date: .omitted, time: .shortened))] DONNA › \(text)")
        for hint in DayAdvisor.hints(modelContext: context, now: time) {
            PersonaLog.add("   HINWEIS (\(hint.kind)) › \(hint.text) ⟨\(hint.actions.map(\.label).joined(separator: " | "))⟩")
        }
        if let prep = Preparation.hint(modelContext: context, now: time) {
            PersonaLog.add("   HINWEIS (\(prep.kind)) › \(prep.text) ⟨\(prep.actions.map(\.label).joined(separator: " | "))⟩")
        }
    }

    private func notifications(_ who: String, from time: Date) {
        let settings = NotificationSettings(morning: DateComponents(hour: 7, minute: 30), evening: DateComponents(hour: 20, minute: 30), followUps: true)
        let today = NotificationPlanner.plan(modelContext: context, settings: settings, now: time).filter { cal.isDate($0.date, inSameDayAs: time) }
        PersonaLog.add("\(who) [Mitteilungen heute ab \(time.formatted(date: .omitted, time: .shortened)): \(today.count)]")
        for n in today { PersonaLog.add("   📱 \(n.date.formatted(date: .omitted, time: .shortened)) „\(n.title)“ – \(n.body)") }
    }

    private func evening(_ who: String, at time: Date) {
        let settings = NotificationSettings(morning: nil, evening: DateComponents(hour: 20, minute: 30), followUps: true)
        if let recap = EveningRecap.current(in: all(RoutineOccurrence.self), closedOn: "", settings: settings, now: time) {
            PersonaLog.add("\(who) [Abendrückblick \(time.formatted(date: .omitted, time: .shortened))] Karte „Dein Abend“ › \(recap.text) · offen: \(recap.open.map(\.title)) · noch geplant: \(recap.later.map(\.title)) · Gründe: \(SkipReason.all)")
        } else {
            PersonaLog.add("\(who) [Abendrückblick \(time.formatted(date: .omitted, time: .shortened))] keine Karte")
        }
        let overview = OverviewAnswers.answer(.today, modelContext: context, now: time)
        PersonaLog.add("   (Überblick um diese Zeit: \(overview))")
    }

    // MARK: - Mira, 21, first semester, never used a planner

    func testMiraFirstDay() async {
        header("Mira, 21 — erster Tag")
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })

        // Onboarding as OnboardingView.finish() leaves it: defaults kept (23:00/7:00, „Morgens"), only „Lernen" picked.
        _ = handler.execute(.setSleepWindow(bedtime: clock(23), wakeTime: clock(7)))
        for (key, value) in [("productive_time_of_day", "morning"), ("productive_hours_start", "8"), ("productive_hours_end", "12")] {
            _ = handler.execute(.setExplicitPreference(key: key, value: value))
        }
        RoutineSetup.defaults.set(["learning"], forKey: RoutineSetup.wishesKey)
        _ = handler.execute(.postAssistantMessage(
            content: "Du möchtest dir regelmäßig Zeit nehmen für Lernen. Sollen wir kurz klären, wie oft und wann?",
            outputType: .interpretation, isLocalOnly: true,
            actionsJSON: HintPayload(kind: .timing, actions: [
                HintAction(label: "Ja, gern", effect: .say, value: RoutineSetup.startLabel),
                HintAction(label: "Später", effect: .close),
            ]).json))
        PersonaLog.add("Mira [Onboarding: 5 Seiten, Standardwerte übernommen, „Lernen“ angetippt, kein API-Schlüssel]")
        PersonaLog.add("   DONNA › \(messages().last!.content) ⟨Ja, gern | Später⟩")

        await say("Mira", "hallo", chat)
        await say("Mira", "was kannst du", chat)
        let invite = messages().first { $0.actionsJSON != nil }!
        await tap("Mira", "Ja, gern", on: invite, chat)
        // Her own words, in the order she would type them, whatever DONNA asks.
        for text in ["ich will mehr lernen", "so 2 stunden am tag?", "nachmittags", "ja"] {
            await say("Mira", text, chat)
        }
        if chat.phase == .awaitingConsent { tapConfirm("Mira", chat) }
        await say("Mira", "morgen 10 uhr vorlesung mathe", chat)
        await say("Mira", "ich muss noch das buch für ana bestellen", chat)
        await say("Mira", "was hab ich morgen", chat)
        dump("Mira")

        morning("Mira (nächster Morgen)", at: at(1, 7, 30))
        notifications("Mira (morgen)", from: at(1, 7))
        evening("Mira (morgen Abend)", at: at(1, 20, 45))
        await say("Mira", "ok danke", chat)
    }

    // MARK: - Jonas, 24, student with a café job and changing shifts

    /// First full hour after the test starts (chat steps run on the real clock), at most 17:00.
    private var h0: Int { min(cal.component(.hour, from: testNow) + 1, 17) }

    private func jonasWeek() {
        // Entered by hand before the test day: learning, gym, then the evening shift; Saturday shift.
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: clock(h0), durationMinutes: 120, category: .learning, startDate: at(0, 0))))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Gym", frequency: .daily, preferredTimeOfDay: clock(h0 + 2), durationMinutes: 60, category: .sport, startDate: at(0, 0))))
        _ = handler.execute(.createEvent(title: "Schicht", start: clock(h0 + 3), end: clock(min(h0 + 7, 23)), locked: false, notes: nil))
        _ = handler.execute(.createEvent(title: "Schicht", start: at(2, 8), end: at(2, 14), locked: false, notes: nil))
        _ = handler.execute(.setSleepWindow(bedtime: clock(0, 30), wakeTime: clock(8, 30)))
        DONNAUndoManager.shared.clear()
    }

    func testJonasShiftDay() async {
        header("Jonas, 24 — Tag mit Schichtwechsel")
        jonasWeek()
        morning("Jonas", at: clock(8, 45))
        notifications("Jonas", from: clock(8, 30))
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })

        await say("Jonas", "hab do doch keine schicht, dafür fr 15-20", chat)
        if chat.phase == .awaitingConsent { tapConfirm("Jonas", chat) }
        await say("Jonas", "schicht sa 8-14", chat)
        if chat.phase == .awaitingConsent { tapConfirm("Jonas", chat) }
        await say("Jonas", "zwischen den schichten lernen", chat)
        if chat.phase == .awaitingConsent { tapConfirm("Jonas", chat) }
        await say("Jonas", "heute fußball statt gym", chat)
        if chat.phase == .awaitingConsent { tapConfirm("Jonas", chat) }
        await say("Jonas", "fußball war geil 2h", chat)
        if chat.phase == .awaitingConsent { tapConfirm("Jonas", chat) }
        await say("Jonas", "verschieb das lernen auf morgen", chat)
        if chat.phase == .awaitingConsent { tapConfirm("Jonas", chat) }
        await say("Jonas", "doch nicht", chat)
        if chat.phase == .awaitingConsent { tapConfirm("Jonas", chat) }
        PersonaLog.add("   (Rückgängig verfügbar: \(DONNAUndoManager.shared.pendingSnapshot != nil ? "ja, „\(DONNAUndoManager.shared.actionLabel ?? "")“" : "nein"))")
        dump("Jonas")
        evening("Jonas", at: clock(21, 30))
    }

    // MARK: - Sabine, 43, two kids, part-time job, 30 seconds and one hand

    func testSabineBusyDay() async {
        header("Sabine, 43 — 30 Sekunden, eine Hand")
        _ = handler.execute(.setSleepWindow(bedtime: clock(22, 30), wakeTime: clock(6, 15)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Spazieren", frequency: .daily, preferredTimeOfDay: clock(h0, 30), durationMinutes: 30, category: .sport, startDate: at(0, 0))))
        DONNAUndoManager.shared.clear()
        morning("Sabine", at: clock(6, 30))
        notifications("Sabine", from: clock(6, 15))
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })

        for text in ["zahnarzt mi 8:30", "elternabend donnerstag 19 uhr", "geschenk für lea bis samstag", "irgendwann nächste woche steuer"] {
            await say("Sabine", text, chat)
            if chat.phase == .awaitingConsent { await say("Sabine", "ja", chat) }
        }
        await say("Sabine", "zahnarzt mi 8.30 elternabend do 19uhr", chat)
        if chat.phase == .awaitingConsent { await say("Sabine", "ja", chat) }
        await say("Sabine", "was steht heute an", chat)
        dump("Sabine")
        evening("Sabine", at: clock(21))
    }

    // MARK: - What the device reads on its own (no network)

    func testWhatTheDeviceReads() {
        header("Was das Gerät allein versteht")
        jonasWeek()
        let jonas = "hab do doch keine schicht, dafür fr 15-20"
        let found = EntryTalk.mentionedEntry(in: jonas, modelContext: context)
        PersonaLog.add("„\(jonas)“ → Eintrag gefunden: \(found?.subject.title ?? "nein") \(found?.start.map { $0.formatted() } ?? ""), Änderung: \(found.flatMap { EntryTalk.change(in: jonas, for: $0) }.map { "\($0)" } ?? "keine")")
        PersonaLog.add("   Tage darin: \(DayWords.hits(in: jonas).map { "\($0)" })")
        for text in ["zahnarzt mi 8:30", "elternabend donnerstag 19 uhr", "geschenk für lea bis samstag", "irgendwann nächste woche steuer",
                     "was hab ich morgen", "was steht heute an", "so 2 stunden am tag?", "doch nicht", "ok danke", "hallo", "ja"] {
            PersonaLog.add("„\(text)“ → Überblick: \(OverviewAnswers.detect(text).map { "\($0)" } ?? "–"), Hilfe: \(AppHelpAnswers.detect(text).map { "\($0)" } ?? "–"), verlässt Einrichtung: \(RoutineSetup.isUnrelated(text)), Tag: \(DayWords.single(in: text).map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "–"), Korrektur: \(Correction.concerns(text, title: "Lernen"))")
        }
    }

    // MARK: - Recovery: what the persona does after a failure (written after seeing it)

    /// Taps the quick reply that fits the wish, otherwise the first one.
    private func pick(_ who: String, _ wanted: [String], _ chat: InteractionOrchestrator) async {
        let replies = chat.quickReplies
        guard let choice = replies.first(where: { r in wanted.contains { r.localizedCaseInsensitiveContains($0) } }) ?? replies.first else {
            PersonaLog.add("\(who) [keine Knöpfe da]")
            return
        }
        PersonaLog.add("\(who) [tippt Knopf „\(choice)“]")
        steps -= 1
        await say(who, choice, chat)
    }

    func testMiraSetsUpLearningWithButtons() async {
        header("Mira — Lernen nur mit Knöpfen einrichten")
        RoutineSetup.defaults.set(["learning"], forKey: RoutineSetup.wishesKey)
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Mira", RoutineSetup.startLabel, chat)
        var rounds = 0
        while (chat.phase == .clarifying || !chat.quickReplies.isEmpty), rounds < 8 {
            rounds += 1
            await pick("Mira", ["Studium", "Täglich", "Nachmittag", "2 Stunden", "120", "Ja"], chat)
        }
        if chat.phase == .awaitingConsent { tapConfirm("Mira", chat) }
        dump("Mira (Knöpfe)")
    }

    func testRecoveryAfterFailures() async {
        header("Erholung nach Fehlern")
        jonasWeek()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        // Jonas, after „Das kann ich nicht.": says it again, more plainly.
        await say("Jonas", "lösch die schicht heute", chat)
        if chat.phase == .awaitingConsent { tapConfirm("Jonas", chat) }
        await say("Jonas", "schicht fr 15-20", chat)
        // Sabine, after getting a week overview instead of a task.
        await say("Sabine", "aufgabe steuer nächste woche", chat)
        if chat.phase == .awaitingConsent { tapConfirm("Sabine", chat) }
        dump("Erholung")
    }

    // MARK: - Findings that are bugs (expected failures keep the suite green; IDs as in run-1.md)

    func testR1_01_TaskNextWeekIsNotAnOverviewQuestion() {
        // Fixed before run 2 (TaskTalk); more cases in BeforeRun2Tests.
        XCTAssertNil(OverviewAnswers.detect("irgendwann nächste woche steuer"))
    }

    func testR1_02_QuestionMarkDoesNotEndRoutineSetup() {
        // Fixed before run 2 (RoutineSetup.isUnrelated reads the answer first).
        XCTAssertFalse(RoutineSetup.isUnrelated("so 2 stunden am tag?"))
    }

    func testR1_03_ShiftIsFoundByItsName() async {
        // Fixed before run 2 (SwapTalk). The sentence is Jonas' own, with today's and tomorrow's weekday
        // („do", „fr" on the test day), so it holds on every day of the week.
        jonasWeek()
        let short = ["am so", "mo", "di", "mi", "do", "fr", "sa"]
        let today = short[cal.component(.weekday, from: testNow) - 1], tomorrow = short[cal.component(.weekday, from: at(1, 0)) - 1]
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await chat.process(userInput: "hab \(today) doch keine schicht, dafür \(tomorrow) 15-20")
        XCTAssertEqual(chat.phase, .awaitingConsent, chat.lastAssistantMessage ?? "")
        XCTAssertTrue(chat.currentProposal?.contains("„Schicht“ von") == true, chat.currentProposal ?? "")
    }

    func testR1_04_ShortWeekdaysAreReadOnTheDevice() {
        let wednesday = (1...7).map { at($0, 0) }.first { cal.component(.weekday, from: $0) == 4 }!
        // Fixed before run 2 (DayWords.shortNames).
        XCTAssertEqual(DayWords.single(in: "zahnarzt mi 8:30"), cal.startOfDay(for: wednesday))
    }

    func testR1_05_MovingOntoTheSameRoutineSaysSo() async {
        jonasWeek()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await chat.process(userInput: "verschieb das lernen auf morgen")
        // Fixed before run 2: the card names the overlap (proposalWarning) and offers the next free time.
        let card = (chat.currentProposal ?? "") + " " + (chat.proposalWarning ?? "")
        chat.confirm()
        let tomorrow = all(RoutineOccurrence.self).filter { $0.routine?.title == "Lernen" && cal.isDate($0.scheduledDate, inSameDayAs: at(1, 0)) }
        XCTAssertTrue(tomorrow.count == 1 || card.contains("schon"), "card: \(card), tomorrow: \(tomorrow.count)")
    }

    func testR1_06_DochNichtRightAfterAChangeTakesItBack() async {
        jonasWeek()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await chat.process(userInput: "verschieb das lernen auf morgen")
        chat.confirm()
        let before = PersonaNetworkGuard.stopped
        await chat.process(userInput: "doch nicht")
        // Fixed before run 2 (UndoTalk): read on the device, DONNA names the change and asks once.
        XCTAssertEqual(PersonaNetworkGuard.stopped, before, "went to the model")
        XCTAssertEqual(chat.phase, .awaitingConsent)
    }

    func testR1_07_TomorrowIsAnsweredOnTheDevice() {
        // Fixed before run 2 (OverviewAnswers.Kind.tomorrow).
        XCTAssertNotNil(OverviewAnswers.detect("was hab ich morgen"))
    }

    // MARK: - Real Gemini answers (only with TEST_RUNNER_PERSONA_REAL=1, at most 5 requests)

    func testRealModelSentences() async throws {
        try XCTSkipUnless(PersonaNetworkGuard.allowReal, "set TEST_RUNNER_PERSONA_REAL=1 TEST_RUNNER_DONNA_EVAL=1 (uses up to 5 of the ~20 daily Gemini requests)")
        header("Echte Gemini-Antworten (max. \(PersonaNetworkGuard.cap) Anfragen)")
        jonasWeek()
        let sentences: [(String, String)] = [
            // Only sentences the device still hands to the model (before run 2: the shift and
            // „was hab ich morgen" are read on the device now).
            ("Sabine", "zahnarzt mi 8.30 elternabend do 19uhr"),
            ("Sabine", "geschenk für lea bis samstag"),
            ("Jonas", "heute fußball statt gym"),
            ("Mira", "morgen 10 uhr vorlesung mathe"),
            ("Mira", "ich muss noch das buch für ana bestellen"),
        ]
        for (who, text) in sentences {
            guard PersonaNetworkGuard.forwarded < PersonaNetworkGuard.cap - 1 else {
                PersonaLog.add("\(who) › \(text)  [nicht gesendet: Anfragen-Budget verbraucht]")
                continue
            }
            let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
            let before = PersonaNetworkGuard.forwarded
            await say(who, text, chat)
            PersonaLog.add("   (echte Anfragen für diesen Satz: \(PersonaNetworkGuard.forwarded - before), gesamt \(PersonaNetworkGuard.forwarded))")
            if chat.phase == .awaitingConsent { tapConfirm(who, chat) }
        }
        dump("Gemini-Sätze")
    }
}
