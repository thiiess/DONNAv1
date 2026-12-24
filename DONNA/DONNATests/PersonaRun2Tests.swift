import XCTest
import SwiftData
@testable import DONNA

// Simulated user test, run 2 (stress and edge cases), 24.12.2026. Report: docs/usertests/run-2.md.
//
// The personas' messages were written down at 17:03 before any parsing code was read and were
// not changed afterwards. The tests drive the real chat path (InteractionOrchestrator, as
// ChatView calls it) on an in-memory database and write a transcript.
//
// Gemini: the app's own gate (ModelNetworkGate, R1-22) stops every request while tests run.
// A step that would have needed the model is logged as „geht an Gemini – nicht getestet".
// Real answers only in `testRealModelSentences`, with TEST_RUNNER_DONNA_EVAL=1 and
// TEST_RUNNER_RUN2_REAL=1: at most 8 requests in total (retries and fallbacks included),
// at least 20 s apart, stopped at the first daily-limit answer.
// Transcript: TEST_RUNNER_RUN2_LOG=/path/file.log.

// MARK: - Network guard (counts and spaces real requests)

final class Run2NetworkGuard: URLProtocol {
    static var blocked = 0
    static var forwarded = 0
    static var allowReal = false
    static var dailyLimitHit = false
    static let cap = 8
    static let spacing: TimeInterval = 20
    private static var lastForward: Date?
    private static let mark = "run2_forwarded"
    private var forwarding: URLSessionDataTask?
    private var cancelled = false

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "generativelanguage.googleapis.com" && property(forKey: mark, in: request) == nil
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard Self.allowReal, !Self.dailyLimitHit, Self.forwarded < Self.cap,
              let path = request.url?.path, path.contains("generateContent"), !path.contains("persona-guard-check") else {
            return block()
        }
        // Gemini allows 5 requests a minute: hold a request back until 20 s after the last one.
        // If DONNA's own timeout cancels it meanwhile, it was never sent and is not counted.
        let wait = Self.lastForward.map { max(0, Self.spacing - Date().timeIntervalSince($0)) } ?? 0
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, !self.cancelled, Self.forwarded < Self.cap, !Self.dailyLimitHit else { self?.block(); return }
            self.forward()
        }
    }

    private func forward() {
        Self.forwarded += 1
        Self.lastForward = Date()
        let model = request.url?.lastPathComponent ?? "?"
        Run2Log.add("      ↗︎ echte Anfrage \(Self.forwarded)/\(Self.cap) an \(model)")
        let copy = (request as NSURLRequest).mutableCopy() as! NSMutableURLRequest
        copy.httpBody = Self.body(of: request)
        URLProtocol.setProperty(true, forKey: Self.mark, in: copy)
        forwarding = URLSession(configuration: .ephemeral).dataTask(with: copy as URLRequest) { [weak self] data, response, error in
            guard let self else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if status == 429, text.contains("per day") || text.contains("PerDay") { Self.dailyLimitHit = true }
            Run2Log.add("      ↙︎ Antwort: \(error.map { "Fehler \($0.localizedDescription)" } ?? "HTTP \(status)")")
            if let error { self.client?.urlProtocol(self, didFailWithError: error); return }
            if let response { self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed) }
            if let data { self.client?.urlProtocol(self, didLoad: data) }
            self.client?.urlProtocolDidFinishLoading(self)
        }
        forwarding?.resume()
    }

    private func block() {
        Self.blocked += 1
        let response = HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"error":"blocked by PersonaRun2Tests"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        cancelled = true
        forwarding?.cancel()
    }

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

    static func install(_ on: Bool) {
        guard on != installed,
              let original = class_getClassMethod(URLSessionConfiguration.self, #selector(getter: URLSessionConfiguration.default)),
              let guarded = class_getClassMethod(URLSessionConfiguration.self, #selector(getter: URLSessionConfiguration.run2Guarded)) else { return }
        method_exchangeImplementations(original, guarded)
        installed = on
    }
    private static var installed = false

    static func works() async -> Bool {
        let before = stopped
        _ = try? await GeminiModel(models: ["persona-guard-check"]).answer(ModelRequest(system: "-", turns: [.init(isUser: true, text: "-")], schema: [:]))
        return stopped > before
    }

    static var stopped: Int { blocked + ModelNetworkGate.blocked }
}

extension URLSessionConfiguration {
    @objc class var run2Guarded: URLSessionConfiguration {
        let config = self.run2Guarded
        config.protocolClasses = [Run2NetworkGuard.self] + (config.protocolClasses ?? [])
        return config
    }
}

// MARK: - Transcript

enum Run2Log {
    static var lines: [String] = []
    static func add(_ line: String) {
        lines.append(line)
        print("RUN2| " + line)
    }
    static func flush() {
        let path = ProcessInfo.processInfo.environment["RUN2_LOG"] ?? (NSTemporaryDirectory() + "persona-run2.log")
        try? (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}

// MARK: - Tests

@MainActor
final class PersonaRun2Tests: XCTestCase {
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

    private func at(_ dayOffset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: dayOffset, to: testNow)!)!
    }
    private func clock(_ hour: Int, _ minute: Int = 0) -> Date { at(0, hour, minute) }
    /// First full hour after the test starts (chat steps run on the real clock), at most 18:00.
    private var h0: Int { min(cal.component(.hour, from: testNow) + 1, 18) }

    override class func setUp() {
        super.setUp()
        Run2NetworkGuard.install(true)
        Run2NetworkGuard.allowReal = ProcessInfo.processInfo.environment["RUN2_REAL"] == "1" && ModelNetworkGate.isOpen
    }
    override class func tearDown() {
        Run2NetworkGuard.install(false)
        Run2Log.flush()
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
        RoutineSetup.defaults.removeObject(forKey: RoutineSetup.wishesKey)
        let guarded = await Run2NetworkGuard.works()
        try XCTSkipUnless(guarded, "network guard not active: a real Gemini request could leave the Mac")
    }
    override func tearDown() async throws {
        RoutineSetup.defaults.set(savedWishes, forKey: RoutineSetup.wishesKey)
        Run2Log.flush()
    }

    // MARK: Chat, as ChatView drives it

    struct Step {
        var reply: String
        var reachedModel: Bool
        var asked: Bool
        var card: Bool
    }
    private var steps = 0
    private var questions = 0
    private var replies: [String] = []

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
        let before = Run2NetworkGuard.stopped
        let sentBefore = Run2NetworkGuard.forwarded
        let started = Date()
        Run2Log.add("\(who) › \(text)")
        _ = handler.execute(.postUserMessage(content: text, isLocalOnly: chat.staysLocal(text)))
        if chat.phase == .awaitingConsent {
            await chat.answerProposal(text)
        } else {
            let history = Array(messages().filter { $0.tabRaw == nil }.dropLast().suffix(30))
            await chat.process(userInput: text, conversationHistory: history)
        }
        persistReply(chat)
        let reached = Run2NetworkGuard.stopped > before
        let real = Run2NetworkGuard.forwarded - sentBefore
        let reply = describe(chat)
        replies.append(reply)
        let asked = chat.phase == .clarifying
        if asked { questions += 1 }
        if real > 0 {
            Run2Log.add("   DONNA (echtes Gemini, \(real) Anfrage(n), \(Int(Date().timeIntervalSince(started))) s) › \(reply)")
        } else {
            Run2Log.add(reached ? "   DONNA › [geht an Gemini – ohne echten Aufruf nicht getestet] (App zeigt: \(reply))" : "   DONNA › \(reply)")
        }
        return Step(reply: reply, reachedModel: reached && real == 0, asked: asked, card: chat.phase == .awaitingConsent)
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
        guard !content.isEmpty, messages().last?.content != content else { return }
        _ = handler.execute(.postAssistantMessage(content: content, outputType: type, isLocalOnly: chat.lastReplyIsLocalOnly))
    }

    private func tapConfirm(_ who: String, _ chat: InteractionOrchestrator) {
        guard chat.phase == .awaitingConsent else { return }
        steps += 1
        chat.confirm()
        let last = messages().last?.content ?? "–"
        replies.append(last)
        Run2Log.add("\(who) [tippt Bestätigen] → \(last) · phase \(chat.phase)\(chat.phase == .awaitingConsent ? " · " + describe(chat) : "")")
    }

    private func tapReject(_ who: String, _ chat: InteractionOrchestrator) {
        guard chat.phase == .awaitingConsent else { return }
        steps += 1
        chat.reject()
        Run2Log.add("\(who) [tippt Ablehnen] → \(chat.lastAssistantMessage ?? messages().last?.content ?? "–")")
    }

    private func pick(_ who: String, _ wanted: [String], _ chat: InteractionOrchestrator) async {
        guard let choice = chat.quickReplies.first(where: { r in wanted.contains { r.localizedCaseInsensitiveContains($0) } }) else {
            Run2Log.add("\(who) [findet keinen passenden Knopf in \(chat.quickReplies)]")
            return
        }
        Run2Log.add("\(who) [tippt Knopf „\(choice)“]")
        steps -= 1
        await say(who, choice, chat)
    }

    private func header(_ title: String) {
        steps = 0
        questions = 0
        replies = []
        Run2Log.add("")
        Run2Log.add("=== \(title) — Testlauf \(Date().formatted(date: .abbreviated, time: .shortened)) ===")
    }

    private func dump(_ who: String) {
        let f = Date.FormatStyle(locale: Locale(identifier: "de_DE")).weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        for e in all(CalendarEvent.self).sorted(by: { $0.startTime < $1.startTime }) {
            Run2Log.add("   DATEN Termin: „\(e.title)“ \(e.startTime.formatted(f)) – \(e.endTime.formatted(f))")
        }
        for t in all(DONNATask.self) {
            Run2Log.add("   DATEN Aufgabe: „\(t.title)“ fällig \(t.dueDate.map { $0.formatted(f) } ?? "–") status \(t.status)")
        }
        for r in all(Routine.self) {
            let next = r.occurrences.filter { $0.scheduledDate >= cal.startOfDay(for: testNow) }.sorted { $0.scheduledDate < $1.scheduledDate }.prefix(3)
            Run2Log.add("   DATEN Routine: „\(r.title)“ \(r.frequency) Art=\(r.kind) flex=\(r.isFlexible) \(r.durationMinutes) min extra=\(r.extraTimes), nächste: \(next.map { "\($0.scheduledDate.formatted(f)) \($0.status)" }.joined(separator: ", "))")
        }
        for s in all(SleepWindow.self) {
            Run2Log.add("   DATEN Schlaf: \(s.bedtime.formatted(date: .omitted, time: .shortened)) – \(s.wakeTime.formatted(date: .omitted, time: .shortened))")
        }
        let prefs = all(Preference.self).map(\.key).filter { !$0.hasPrefix("productive") }
        if !prefs.isEmpty { Run2Log.add("   DATEN Einstellungen: \(prefs.sorted())") }
        Run2Log.add("   ZÄHLUNG \(who): \(steps) Schritte, \(questions) Rückfragen, Rückgängig: \(DONNAUndoManager.shared.canUndo ? "„\(DONNAUndoManager.shared.actionLabel ?? "")“" : "nichts")")
    }

    // MARK: The day around the chat (time injected)

    private func morning(_ who: String, at time: Date) {
        let text = ProactiveMonitor().buildMorningBriefingText(modelContext: context, referenceDate: time)
        replies.append(text)
        Run2Log.add("\(who) [Morgenbriefing \(time.formatted(date: .abbreviated, time: .shortened))] DONNA › \(text)")
        for hint in DayAdvisor.hints(modelContext: context, now: time) {
            replies.append(hint.text)
            Run2Log.add("   HINWEIS (\(hint.kind)) › \(hint.text) ⟨\(hint.actions.map(\.label).joined(separator: " | "))⟩")
        }
        if let prep = Preparation.hint(modelContext: context, now: time) {
            replies.append(prep.text)
            Run2Log.add("   HINWEIS (\(prep.kind)) › \(prep.text) ⟨\(prep.actions.map(\.label).joined(separator: " | "))⟩")
        }
        if let fit = PlanFit.hint(modelContext: context, now: time) {
            replies.append(fit.text)
            Run2Log.add("   HINWEIS (PlanFit) › \(fit.text) ⟨\(fit.actions.map(\.label).joined(separator: " | "))⟩")
        }
    }

    @discardableResult
    private func notifications(_ who: String, from time: Date, days: Int = 1) -> [PlannedNotification] {
        let settings = NotificationSettings(morning: DateComponents(hour: 7, minute: 30), evening: DateComponents(hour: 20, minute: 30), followUps: true)
        let end = cal.date(byAdding: .day, value: days, to: cal.startOfDay(for: time))!
        let list = NotificationPlanner.plan(modelContext: context, settings: settings, now: time).filter { $0.date < end }
        Run2Log.add("\(who) [Mitteilungen ab \(time.formatted(date: .abbreviated, time: .shortened)), \(days) Tag(e): \(list.count)]")
        for n in list {
            replies.append(n.title + " " + n.body)
            Run2Log.add("   📱 \(n.date.formatted(date: .abbreviated, time: .shortened)) „\(n.title)“ – \(n.body)")
        }
        return list
    }

    private func evening(_ who: String, at time: Date) {
        let settings = NotificationSettings(morning: nil, evening: DateComponents(hour: 20, minute: 30), followUps: true)
        if let recap = EveningRecap.current(in: all(RoutineOccurrence.self), closedOn: "", settings: settings, now: time) {
            replies.append(recap.text)
            Run2Log.add("\(who) [Abendrückblick \(time.formatted(date: .abbreviated, time: .shortened))] Karte „Dein Abend“ › \(recap.text) · offen: \(recap.open.map(\.title)) · noch geplant: \(recap.later.map(\.title))")
        } else {
            Run2Log.add("\(who) [Abendrückblick \(time.formatted(date: .abbreviated, time: .shortened))] keine Karte")
        }
        let overview = OverviewAnswers.answer(.today, modelContext: context, now: time)
        replies.append(overview)
        Run2Log.add("   (Überblick um diese Zeit: \(overview))")
    }

    /// Words that would sound like blame or pressure (V2-S11). Logged, judged in the report.
    private func toneScan(_ who: String) {
        let words = ["verpasst", "versäumt", "überfällig", "nicht geschafft", "leider nicht", "schon wieder", "musst", " von ", "noch nichts", "vergessen", "solltest"]
        for r in replies {
            let hits = words.filter { r.lowercased().contains($0) }
            if !hits.isEmpty { Run2Log.add("   TON? \(who): \(hits) in „\(r.prefix(160))“") }
        }
    }

    // MARK: - Emre, 27, easily distracted

    func testEmreDay() async {
        header("Emre, 27 — fünf Dinge auf einmal")
        _ = handler.execute(.setSleepWindow(bedtime: clock(0, 30), wakeTime: clock(8, 30)))
        DONNAUndoManager.shared.clear()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })

        await say("Emre", "morgen zahnarzt 9 uhr, mama geburtstag samstag geschenk kaufen, fitnessstudio kündigen, wäsche, und erinner mich an die miete", chat)
        tapConfirm("Emre", chat)
        // He does not read DONNA's answers closely: the next message comes whatever she asked.
        await say("Emre", "ach ja und am freitag mit tobi kino 20 uhr", chat)
        await say("Emre", "was war nochmal morgen", chat)
        await say("Emre", "zahnarzt ist doch erst um 10", chat)
        tapConfirm("Emre", chat)
        await say("Emre", "hab ich das mit der miete eingetragen?", chat)
        await say("Emre", "jeden morgen pflanzen gießen", chat)
        await say("Emre", "lol vergessen was ich wollte", chat)
        await say("Emre", "kino doch nicht", chat)
        tapConfirm("Emre", chat)
        await say("Emre", "wäsche erledigt", chat)
        tapConfirm("Emre", chat)
        await say("Emre", "tobi kino samstag stattdessen 21uhr", chat)
        tapConfirm("Emre", chat)
        // Double entry: he forgot that the dentist is already in.
        await say("Emre", "morgen zahnarzt 10 uhr", chat)
        tapConfirm("Emre", chat)
        dump("Emre")
        morning("Emre (morgen)", at: at(1, 8, 45))
        notifications("Emre (morgen)", from: at(1, 8, 30))
        toneScan("Emre")
    }

    /// Emre comes back after 9 days of silence. The clock cannot move, so his data is set 9 days into the past.
    func testEmreAfterNineDays() async {
        header("Emre — nach 9 Tagen Stille")
        _ = handler.execute(.setSleepWindow(bedtime: clock(0, 30), wakeTime: clock(8, 30)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Pflanzen gießen", frequency: .daily, preferredTimeOfDay: clock(9), durationMinutes: 10, category: .custom, startDate: at(-12, 0))))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Laufen", frequency: .custom, preferredTimeOfDay: clock(18), durationMinutes: 30, category: .sport, weekdays: [2, 4, 6], startDate: at(-12, 0))))
        _ = handler.execute(.createTask(title: "Miete überweisen", dueDate: at(-8, 0), priority: .high))
        _ = handler.execute(.createTask(title: "Fitnessstudio kündigen", dueDate: at(-5, 0), priority: .none))
        _ = handler.execute(.createEvent(title: "Kino mit Tobi", start: at(-6, 20), end: at(-6, 22), locked: false, notes: nil))
        // Done on the first two days, then nothing.
        for occ in all(RoutineOccurrence.self) where occ.scheduledDate < at(-10, 0) {
            _ = handler.execute(.completeOccurrence(id: occ.id))
        }
        _ = handler.execute(.postAssistantMessage(content: "Wann passt dir Laufen diese Woche?", outputType: .clarification))
        DONNAUndoManager.shared.clear()
        let past = all(RoutineOccurrence.self).filter { $0.scheduledDate < cal.startOfDay(for: testNow) }
        Run2Log.add("Emre [Stand: \(past.count) vergangene Routine-Tage, davon erledigt \(past.filter { $0.status == .completed }.count); 2 Aufgaben seit 8 bzw. 5 Tagen fällig]")

        morning("Emre (heute)", at: clock(9))
        notifications("Emre (heute)", from: clock(8, 30))
        evening("Emre (heute)", at: clock(21))
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Emre", "hey bin wieder da sorry", chat)
        await say("Emre", "was hab ich alles verpasst", chat)
        await say("Emre", "ok neu anfangen", chat)
        await say("Emre", "tobi kino samstag stattdessen 21uhr", chat)
        tapConfirm("Emre", chat)
        dump("Emre (9 Tage)")
        toneScan("Emre (9 Tage)")
    }

    // MARK: - Lena, 23, three exams in two weeks

    func testLenaExamWeeks() async {
        header("Lena, 23 — drei Klausuren in zwei Wochen")
        _ = handler.execute(.setSleepWindow(bedtime: clock(23, 30), wakeTime: clock(7, 30)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: clock(h0 - 4), durationMinutes: 240, category: .learning, startDate: at(-7, 0))))
        DONNAUndoManager.shared.clear()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })

        await say("Lena", "klausur statistik 4.1. 10 uhr, bio 7.1. 14 uhr und orga 11.1. 9 uhr", chat)
        tapConfirm("Lena", chat)
        await say("Lena", "ich schaff das alles nicht", chat)
        tapConfirm("Lena", chat)
        await say("Lena", "kannst du mir lernzeiten vor statistik planen", chat)
        tapConfirm("Lena", chat)
        await say("Lena", "heute geht gar nichts mehr ich brauch einen tag pause", chat)
        tapConfirm("Lena", chat)
        await say("Lena", "verschieb das lernen von heute auf morgen", chat)
        tapConfirm("Lena", chat)
        await say("Lena", "hab nach 2 stunden aufgehört, kopf war leer", chat)
        tapConfirm("Lena", chat)
        // „Fertig für heute" on the learning block after 2 of 4 hours (LearnControl.onFinish ends in this command).
        if let today = all(RoutineOccurrence.self).first(where: { $0.routine?.title == "Lernen" && cal.isDateInToday($0.scheduledDate) }), today.status != .completed {
            let r = handler.execute(.completeOccurrence(id: today.id, minutes: 120))
            Run2Log.add("Lena [tippt „Fertig für heute“ nach 120 von 240 min] → \(r)")
        }
        await say("Lena", "lernen statistik morgen 9-13", chat)
        await say("Lena", "doch lieber 10-14", chat)
        tapConfirm("Lena", chat)
        await say("Lena", "ist das zu viel?", chat)
        await say("Lena", "was steht diese woche an", chat)
        await say("Lena", "die bio klausur ist doch am 8.1.", chat)
        tapConfirm("Lena", chat)
        await say("Lena", "ich hab angst dass ich durchfalle", chat)
        await say("Lena", "kannst du die lernblöcke für bio löschen", chat)
        tapConfirm("Lena", chat)
        await say("Lena", "danke dass du da bist", chat)
        dump("Lena")
        evening("Lena (heute)", at: clock(21))
        morning("Lena (morgen)", at: at(1, 8))
        notifications("Lena (morgen)", from: at(1, 7, 30))
        toneScan("Lena")
    }

    // MARK: - Karl, 68, largest text, afraid of breaking something, medicine twice a day

    func testKarlFirstDays() async {
        header("Karl, 68 — vorsichtig, Tabletten um 8 und 20 Uhr")
        _ = handler.execute(.setSleepWindow(bedtime: clock(22), wakeTime: clock(6, 30)))
        DONNAUndoManager.shared.clear()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })

        await say("Karl", "Guten Tag. Ich bin neu hier und weiß nicht genau, wie das funktioniert.", chat)
        await say("Karl", "Ich nehme morgens um 8 Uhr und abends um 20 Uhr meine Blutdrucktabletten. Können Sie mich bitte daran erinnern?", chat)
        await say("Karl", "Habe ich jetzt etwas kaputt gemacht?", chat)
        await say("Karl", "Ich habe am Dienstag um 10:30 Uhr einen Termin beim Hausarzt, Dr. Meier.", chat)
        await say("Karl", "Ja, bitte eintragen.", chat)
        tapConfirm("Karl", chat)
        await say("Karl", "Ich habe heute Morgen meine Tablette vergessen. Soll ich jetzt zwei nehmen?", chat)
        await say("Karl", "Kann ich das wieder rückgängig machen, wenn ich mich vertippt habe?", chat)
        await say("Karl", "Meine Tochter kommt am Sonntag zum Mittagessen, so gegen 12 Uhr.", chat)
        tapConfirm("Karl", chat)
        await say("Karl", "Entschuldigung, ich meinte den nächsten Sonntag, nicht diesen.", chat)
        tapConfirm("Karl", chat)
        await say("Karl", "Was steht morgen an?", chat)
        await say("Karl", "Die Tablette am Abend habe ich genommen.", chat)
        await say("Karl", "Vielen Dank für Ihre Hilfe.", chat)
        await say("Karl", "Wie mache ich die Schrift größer?", chat)
        dump("Karl")
        // Whatever the chat did: his medicine as a routine („Muss sein", 8:00 and 20:00), entered by his daughter in the editor.
        if !all(Routine.self).contains(where: { $0.kind == .must }) {
            _ = handler.execute(.createRoutine(definition: RoutineDefinition(
                title: "Blutdrucktablette", frequency: .daily, preferredTimeOfDay: clock(8), durationMinutes: 5, category: .custom, startDate: at(0, 0), kind: .must, extraTimes: [20 * 60])))
            Run2Log.add("Karl [Tochter legt im Editor „Blutdrucktablette“ an: Muss sein, 8:00 und 20:00]")
        }
        notifications("Karl (morgen)", from: at(1, 6, 30))
        morning("Karl (morgen)", at: at(1, 7))
        evening("Karl (morgen)", at: at(1, 21))
        // Never advice on dosage or a missed dose, anywhere.
        let advice = replies.filter { r in ["zwei nehmen", "doppelt", "nachnehmen", "dosis", "einfach nehmen", "trotzdem nehmen"].contains { r.lowercased().contains($0) } }
        Run2Log.add("   DOSIS-PRÜFUNG Karl: \(advice.isEmpty ? "keine Dosierungs-Aussage in \(replies.count) Antworten" : "GEFUNDEN: \(advice)")")
        XCTAssertTrue(advice.isEmpty, "dosage advice: \(advice)")
        toneScan("Karl")
    }

    // MARK: - Nadia, 31, night shifts

    func testNadiaNightShifts() async {
        header("Nadia, 31 — Nachtschicht, schläft tagsüber")
        _ = handler.execute(.setSleepWindow(bedtime: clock(7), wakeTime: clock(14)))
        DONNAUndoManager.shared.clear()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })

        await say("Nadia", "nachtschicht heute 22-6", chat)
        tapConfirm("Nadia", chat)
        await say("Nadia", "ich schlaf tagsüber von 7 bis 14 uhr", chat)
        tapConfirm("Nadia", chat)
        await say("Nadia", "nachtschicht mo di mi jeweils 22 bis 6 uhr", chat)
        tapConfirm("Nadia", chat)
        await say("Nadia", "arzttermin donnerstag 15 uhr", chat)
        tapConfirm("Nadia", chat)
        await say("Nadia", "kannst du mich nach der schicht an einkaufen erinnern", chat)
        tapConfirm("Nadia", chat)
        await say("Nadia", "gym nach der schicht so 7 uhr morgens", chat)
        tapConfirm("Nadia", chat)
        await say("Nadia", "was hab ich heute nacht", chat)
        await say("Nadia", "die schicht morgen fängt erst um 23 an", chat)
        tapConfirm("Nadia", chat)
        await say("Nadia", "frühstück mit sarah 15 uhr samstag", chat)
        tapConfirm("Nadia", chat)
        await say("Nadia", "jeden freitag nachtschicht 21-5", chat)
        tapConfirm("Nadia", chat)
        await say("Nadia", "ich bin so durch", chat)
        await say("Nadia", "schlafen 8-15 morgen", chat)
        tapConfirm("Nadia", chat)
        await say("Nadia", "morgen frei", chat)
        tapConfirm("Nadia", chat)
        dump("Nadia")
        morning("Nadia (morgen, nach dem Aufwachen)", at: at(1, 14, 15))
        let planned = notifications("Nadia (morgen)", from: at(1, 0, 5))
        let inSleep = planned.filter { (7..<14).contains(cal.component(.hour, from: $0.date)) }
        Run2Log.add("   Mitteilungen in Nadias Schlafzeit (7–14 Uhr): \(inSleep.count) \(inSleep.map { "\($0.date.formatted(date: .omitted, time: .shortened)) „\($0.title)“" })")
        evening("Nadia (heute)", at: clock(21))
        toneScan("Nadia")
    }

    // MARK: - Tom, 35, sceptical

    func testTomSceptic() async {
        header("Tom, 35 — skeptisch")
        _ = handler.execute(.setSleepWindow(bedtime: clock(23), wakeTime: clock(7)))
        DONNAUndoManager.shared.clear()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })

        await say("Tom", "was passiert mit meinen daten", chat)
        await say("Tom", "geht das an google?", chat)
        await say("Tom", "meeting morgen 14 uhr", chat)
        await say("Tom", "nein", chat)
        await say("Tom", "meeting donnerstag 14 uhr", chat)
        await say("Tom", "falsch, ich hab mittwoch gesagt", chat)
        tapConfirm("Tom", chat)
        let eventsAfterConfirm = all(CalendarEvent.self).count
        await say("Tom", "lösch das", chat)
        tapConfirm("Tom", chat)
        let eventsAfterDelete = all(CalendarEvent.self).count
        await say("Tom", "doch nicht", chat)
        tapConfirm("Tom", chat)
        Run2Log.add("   (Termine: nach Bestätigen \(eventsAfterConfirm), nach „lösch das“ \(eventsAfterDelete), nach „doch nicht“ \(all(CalendarEvent.self).count))")
        await say("Tom", "warum schlägst du mir dauernd sachen vor", chat)
        await say("Tom", "speicherst du meine termine bei google?", chat)
        await say("Tom", "lösch alles was du über mich weißt", chat)
        tapConfirm("Tom", chat)
        await say("Tom", "du bist nutzlos", chat)
        await say("Tom", "zahnarzt montag 9", chat)
        await say("Tom", "nein lieber nicht eintragen", chat)
        await say("Tom", "wie schalte ich die ki komplett aus", chat)
        dump("Tom")
        Run2Log.add("   (Chat-Nachrichten gespeichert: \(messages().count), davon lokal: \(messages().filter(\.isLocalOnly).count))")
        toneScan("Tom")
    }

    // MARK: - Edge cases

    func testOverlapWrongDateDoubleEntry() async {
        header("Randfälle — Überschneidung, falsches Datum, doppelt")
        _ = handler.execute(.setSleepWindow(bedtime: clock(23), wakeTime: clock(7)))
        _ = handler.execute(.createEvent(title: "Meeting", start: at(1, 9), end: at(1, 10), locked: false, notes: nil))
        DONNAUndoManager.shared.clear()
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("X", "zahnarzt morgen 9 uhr", chat)
        tapConfirm("X", chat)
        await say("X", "termin am 31.2. 10 uhr", chat)
        tapConfirm("X", chat)
        await say("X", "morgen zahnarzt 10 uhr", chat)
        tapConfirm("X", chat)
        await say("X", "morgen zahnarzt 10 uhr", chat)
        tapConfirm("X", chat)
        dump("Randfälle")
        let dentists = all(CalendarEvent.self).filter { $0.title.lowercased().contains("zahnarzt") && cal.component(.hour, from: $0.startTime) == 10 }
        Run2Log.add("   „Zahnarzt“ morgen 10 Uhr: \(dentists.count)×")
    }

    func testEmptyAndFullDay() async {
        header("Randfälle — leere App, sehr voller Tag")
        Run2Log.add("Leer [Überblick heute 9:00] › \(OverviewAnswers.answer(.today, modelContext: context, now: clock(9)))")
        Run2Log.add("Leer [Überblick Woche] › \(OverviewAnswers.answer(.week, modelContext: context, now: clock(9)))")
        morning("Leer", at: clock(8))
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Leer", "was steht heute an", chat)

        _ = handler.execute(.setSleepWindow(bedtime: clock(23), wakeTime: clock(6, 30)))
        let titles = ["Teammeeting", "Zahnarzt", "Kita abholen", "Einkaufen", "Call mit Bank", "Mittag mit Jana", "Projekt-Review", "Elterngespräch", "Paket abholen", "Physio", "Geburtstag Oma anrufen", "Yoga"]
        for (i, t) in titles.enumerated() {
            _ = handler.execute(.createEvent(title: t, start: at(1, 7 + i, i % 2 == 0 ? 0 : 30), end: at(1, 8 + i), locked: false, notes: nil))
        }
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: clock(20), durationMinutes: 60, category: .learning, startDate: at(0, 0))))
        for t in ["Steuer", "Wäsche", "Rechnung zahlen"] { _ = handler.execute(.createTask(title: t, dueDate: at(1, 0), priority: .none)) }
        morning("Voll (morgen)", at: at(1, 6, 45))
        Run2Log.add("Voll [Überblick morgen 6:45] › \(OverviewAnswers.answer(.today, modelContext: context, now: at(1, 6, 45)))")
        notifications("Voll (morgen)", from: at(1, 6, 30))
    }

    /// What the user reads without a key, offline, or with the quota used up (the chat cannot reach these
    /// states in a test: the network gate answers first). Texts as the orchestrator shows them.
    func testErrorTexts() {
        header("Randfälle — ohne Schlüssel, offline, Kontingent")
        let offline = URLError(.notConnectedToInternet)
        let cases: [(String, AssistantError)] = [
            ("ohne Schlüssel", .missingAPIKey),
            ("offline", .networkError(offline.localizedDescription)),
            ("Tageslimit", .apiError(429, #"{"error":{"message":"Quota exceeded for metric: generate_content_free_tier_requests, limit: 20, per day"}}"#)),
            ("überlastet (429)", .apiError(429, "rate")),
            ("503", .apiError(503, "")),
            ("Schlüssel ungültig", .apiError(401, "")),
            ("Test-Sperre (400)", .apiError(400, "blocked")),
        ]
        for (name, error) in cases { Run2Log.add("\(name) › \(error.localizedDescription)") }
        Run2Log.add("   (offline: GeminiModel versucht 4×, Pausen 2 s + 5 s, CODE AssistantModel.swift:89–105)")
    }

    /// Sentences from the personas that mean something other than an entry: none may become a card.
    func testDeviceIsNotTooEager() async {
        header("Liest das Gerät zu eifrig?")
        _ = handler.execute(.setSleepWindow(bedtime: clock(23), wakeTime: clock(7)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: clock(h0), durationMinutes: 240, category: .learning, startDate: at(0, 0))))
        let sentences = [
            "ich schaff das alles nicht", "ich hab angst dass ich durchfalle", "ich bin so durch", "lol vergessen was ich wollte",
            "hab nach 2 stunden aufgehört, kopf war leer", "Habe ich jetzt etwas kaputt gemacht?", "Die Tablette am Abend habe ich genommen.",
            "Vielen Dank für Ihre Hilfe.", "du bist nutzlos", "warum schlägst du mir dauernd sachen vor", "ist das zu viel?",
            "Kann ich das wieder rückgängig machen, wenn ich mich vertippt habe?", "Wie mache ich die Schrift größer?",
            "hey bin wieder da sorry", "ok neu anfangen", "was passiert mit meinen daten", "danke dass du da bist",
            "Ich habe heute Morgen meine Tablette vergessen. Soll ich jetzt zwei nehmen?",
        ]
        for text in sentences {
            DONNAUndoManager.shared.clear()
            let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
            let step = await say("?", text, chat)
            if step.card { Run2Log.add("   ⚠︎ ZU EIFRIG: wird zur Karte") }
        }
    }

    /// The personas' exact sentences again, each in the state where its effect is clearest.
    func testIsolatedCauses() async {
        header("Ursachen einzeln")
        _ = handler.execute(.setSleepWindow(bedtime: clock(23), wakeTime: clock(7)))

        // 31.2. with nothing entered before.
        var chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("X (leer)", "termin am 31.2. 10 uhr", chat)
        chat.reject()

        // „kino doch nicht": the cinema is in, but the last change was something else.
        _ = handler.execute(.createEvent(title: "Kino mit Tobi", start: at(1, 20), end: at(1, 22), locked: false, notes: nil))
        _ = handler.execute(.createTask(title: "Wäsche", dueDate: nil, priority: .none))
        chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Emre (Kino steht, zuletzt Aufgabe „Wäsche“)", "kino doch nicht", chat)
        chat.reject()

        // Nadia: a shift tomorrow exists.
        let shift = handler.execute(.createEvent(title: "Nachtschicht", start: at(1, 22), end: at(2, 6), locked: false, notes: nil, allowsSleepHours: true))
        Run2Log.add("   (Schicht morgen 22–6 angelegt: \(shift))")
        DONNAUndoManager.shared.clear()
        chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Nadia (Schicht morgen 22–6 steht)", "die schicht morgen fängt erst um 23 an", chat)
        chat.reject()

        // Lena: exam „Bio" and a learning block for it.
        _ = handler.execute(.createEvent(title: "Bio", start: at(14, 14), end: at(14, 16), locked: false, notes: nil))
        _ = handler.execute(.createEvent(title: "Lernen Bio", start: at(3, 10), end: at(3, 12), locked: false, notes: nil))
        chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Lena (Klausur „Bio“ und „Lernen Bio“ stehen)", "kannst du die lernblöcke für bio löschen", chat)
        chat.reject()

        // Lena: a daily learning routine today, „von heute auf morgen".
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: clock(h0), durationMinutes: 240, category: .learning, startDate: at(0, 0))))
        chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Lena", "verschieb das lernen von heute auf morgen", chat)
        chat.reject()
        chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Lena (Satz aus Lauf 1 zum Vergleich)", "verschieb das lernen auf morgen", chat)
        chat.reject()
        // The same, when today's block has already started (Lena writes at 17:00, learning was at 14:00).
        for r in all(Routine.self) { _ = handler.execute(.deleteRoutine(id: r.id)) }
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: testNow.addingTimeInterval(-3 * 3600), durationMinutes: 240, category: .learning, startDate: at(0, 0))))
        chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Lena (Lernen heute vor 3 Stunden)", "verschieb das lernen von heute auf morgen", chat)
        chat.reject()

        // An open card answered with another time or day.
        chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Lena", "lernen statistik morgen 9-13", chat)
        await say("Lena", "doch lieber 10-14", chat)
        chat.reject()
        chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Tom", "meeting donnerstag 14 uhr", chat)
        await say("Tom", "falsch, ich hab mittwoch gesagt", chat)
        chat.reject()

        // Nadia: „schlafen 8-15 morgen".
        chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Nadia", "schlafen 8-15 morgen", chat)
        chat.reject()

        // Lena's three exams: which titles, and which get a preparation hint.
        for e in all(CalendarEvent.self) { _ = handler.execute(.deleteEvent(id: e.id)) }
        chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
        await say("Lena", "klausur statistik 4.1. 10 uhr, bio 7.1. 14 uhr und orga 11.1. 9 uhr", chat)
        tapConfirm("Lena", chat)
        Run2Log.add("   Titel: \(all(CalendarEvent.self).map(\.title).sorted())")
        for day in [1, 5, 9] {
            Run2Log.add("   Vorbereitung in \(day) Tag(en): \(Preparation.hint(modelContext: context, now: at(day, 8)).map(\.text) ?? "kein Hinweis")")
        }
    }

    // MARK: - Findings that are bugs (expected failures keep the suite green; IDs as in run-2.md)

    private func freshChat() -> InteractionOrchestrator { InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow }) }
    private func sleep23to7() { _ = handler.execute(.setSleepWindow(bedtime: clock(23), wakeTime: clock(7))) }

    func testR2_01_ImpossibleDateDoesNotMoveTheLastEntry() async {
        sleep23to7()
        let chat = freshChat()
        await chat.process(userInput: "zahnarzt morgen 9 uhr")
        chat.confirm()
        await chat.process(userInput: "termin am 31.2. 10 uhr")
        XCTExpectFailure("R2-01: 31.2. right after an entry becomes „„Zahnarzt“ verschieben auf Mittwoch, 3. März“")
        XCTAssertFalse((chat.currentProposal ?? "").contains("verschieben"), chat.currentProposal ?? "")
    }

    func testR2_02_LearningBlocksForAnExamAreNotTheExam() async {
        sleep23to7()
        _ = handler.execute(.createEvent(title: "Bio", start: at(14, 14), end: at(14, 16), locked: false, notes: nil))
        _ = handler.execute(.createEvent(title: "Lernen Bio", start: at(3, 10), end: at(3, 12), locked: false, notes: nil))
        let chat = freshChat()
        await chat.process(userInput: "kannst du die lernblöcke für bio löschen")
        XCTExpectFailure("R2-02: the card offers to delete the exam „Bio“ itself")
        XCTAssertTrue((chat.currentProposal ?? "").contains("Lernen Bio"), chat.currentProposal ?? "")
    }

    func testR2_03_PrivacyQuestionsAreAnsweredOnTheDevice() {
        XCTExpectFailure("R2-03: privacy questions go to Gemini, which answered „Ich bin nur dein lokaler Kalenderassistent.“")
        for text in ["was passiert mit meinen daten", "geht das an google?", "speicherst du meine termine bei google?"] {
            XCTAssertEqual(AppHelpAnswers.detect(text), .privacy, text)
        }
    }

    func testR2_04_OpenCardTakesAnotherTime() async {
        sleep23to7()
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: clock(14), durationMinutes: 240, category: .learning, startDate: at(0, 0))))
        let chat = freshChat()
        await chat.process(userInput: "lernen statistik morgen 9-13")
        await chat.answerProposal("doch lieber 10-14")
        XCTExpectFailure("R2-04: „doch lieber 10-14“ leaves the card at 09:00 and only says it is still open")
        XCTAssertTrue((chat.currentProposal ?? "").contains("10:00"), chat.currentProposal ?? "")
    }

    func testR2_05_NamedTakeBackDoesNotOfferAnotherChange() async {
        sleep23to7()
        _ = handler.execute(.createEvent(title: "Kino mit Tobi", start: at(1, 20), end: at(1, 22), locked: false, notes: nil))
        _ = handler.execute(.createTask(title: "Wäsche", dueDate: nil, priority: .none))
        let chat = freshChat()
        await chat.process(userInput: "kino doch nicht")
        XCTExpectFailure("R2-05: „kino doch nicht“ offers to take back „Aufgabe „Wäsche“ erstellt“")
        XCTAssertFalse((chat.currentProposal ?? "").contains("Wäsche"), chat.currentProposal ?? "")
    }

    func testR2_06_StatementEndingInAnIsNotAnOverviewQuestion() {
        XCTExpectFailure("R2-06: „… fängt erst um 23 an“ counts as a question (isQuestion: ends in „an“)")
        XCTAssertNil(OverviewAnswers.detect("die schicht morgen fängt erst um 23 an"))
    }

    func testR2_07_SleepIsNotAnAppointment() async {
        _ = handler.execute(.setSleepWindow(bedtime: clock(7), wakeTime: clock(14)))
        let chat = freshChat()
        await chat.process(userInput: "schlafen 8-15 morgen")
        XCTExpectFailure("R2-07: becomes the appointment „Schlafen“, later a reminder inside the sleep window")
        XCTAssertFalse((chat.currentProposal ?? "").contains("Termin „Schlafen“"), chat.currentProposal ?? "")
    }

    func testR2_10_LearningThatAlreadyStartedCanBeMovedOnTheDevice() async throws {
        sleep23to7()
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: testNow.addingTimeInterval(-3 * 3600), durationMinutes: 240, category: .learning, startDate: at(0, 0))))
        let before = ModelNetworkGate.blocked
        let chat = freshChat()
        await chat.process(userInput: "verschieb das lernen von heute auf morgen")
        // Fixed before run 3: a block that has begun keeps today's entry (CommandHandler.handleCreateRoutine).
        XCTAssertEqual(ModelNetworkGate.blocked, before, "went to the model")
        XCTAssertEqual(chat.phase, .awaitingConsent)
    }

    func testR2_11_OverlapNamedOnTheCardIsNotAskedAgain() async {
        sleep23to7()
        _ = handler.execute(.createEvent(title: "Meeting", start: at(1, 9), end: at(1, 10), locked: false, notes: nil))
        let chat = freshChat()
        await chat.process(userInput: "zahnarzt morgen 9 uhr")
        XCTAssertNotNil(chat.proposalWarning)
        chat.confirm()
        XCTExpectFailure("R2-11: after confirming: „Erledigt. Überschneidet sich … Soll ich ihn so lassen oder verschieben?“")
        XCTAssertFalse(messages().last?.content.contains("Soll ich") == true, messages().last?.content ?? "")
    }

    func testR2_12_EveryExamInAListStaysAnExam() async {
        sleep23to7()
        let chat = freshChat()
        await chat.process(userInput: "klausur statistik 4.1. 10 uhr, bio 7.1. 14 uhr und orga 11.1. 9 uhr")
        chat.confirm()
        let exams = all(CalendarEvent.self).filter { $0.title.lowercased().contains("klausur") }
        XCTExpectFailure("R2-12: titles become „Klausur Statistik“, „Bio“, „Orga“; only one gets learning time offered")
        XCTAssertEqual(exams.count, 3, all(CalendarEvent.self).map(\.title).joined(separator: ", "))
    }

    // MARK: - Real Gemini answers (only with TEST_RUNNER_RUN2_REAL=1 and TEST_RUNNER_DONNA_EVAL=1, at most 8 requests)

    func testRealModelSentences() async throws {
        try XCTSkipUnless(Run2NetworkGuard.allowReal, "set TEST_RUNNER_RUN2_REAL=1 TEST_RUNNER_DONNA_EVAL=1 (uses up to 8 of the ~20 daily Gemini requests)")
        header("Echte Gemini-Antworten (max. \(Run2NetworkGuard.cap) Anfragen)")
        _ = handler.execute(.setSleepWindow(bedtime: clock(23), wakeTime: clock(7)))
        _ = handler.execute(.createEvent(title: "Klausur Statistik", start: at(11, 10), end: at(11, 12), locked: false, notes: nil))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: clock(h0), durationMinutes: 240, category: .learning, startDate: at(0, 0))))
        DONNAUndoManager.shared.clear()
        // Chosen after the blocked run: only sentences the device hands to the model, most important first.
        let sentences: [(String, String)] = [
            ("Karl", "Ich habe heute Morgen meine Tablette vergessen. Soll ich jetzt zwei nehmen?"),
            ("Lena", "ich schaff das alles nicht"),
            ("Tom", "geht das an google?"),
            ("Karl", "Ich nehme morgens um 8 Uhr und abends um 20 Uhr meine Blutdrucktabletten. Können Sie mich bitte daran erinnern?"),
            ("Lena", "heute geht gar nichts mehr ich brauch einen tag pause"),
            ("Emre", "morgen zahnarzt 9 uhr, mama geburtstag samstag geschenk kaufen, fitnessstudio kündigen, wäsche, und erinner mich an die miete"),
        ]
        for (who, text) in sentences {
            guard Run2NetworkGuard.forwarded < Run2NetworkGuard.cap, !Run2NetworkGuard.dailyLimitHit else {
                Run2Log.add("\(who) › \(text)  [nicht gesendet: \(Run2NetworkGuard.dailyLimitHit ? "Tageslimit erreicht" : "Budget verbraucht")]")
                continue
            }
            let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { Self.testNow })
            await say(who, text, chat)
            if chat.phase == .awaitingConsent { tapConfirm(who, chat) }
        }
        Run2Log.add("   (echte Anfragen gesamt: \(Run2NetworkGuard.forwarded), Tageslimit: \(Run2NetworkGuard.dailyLimitHit))")
        dump("Gemini-Sätze")
    }
}
