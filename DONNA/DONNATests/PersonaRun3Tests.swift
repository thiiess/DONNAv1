import XCTest
import SwiftData
@testable import DONNA

// Simulated user test, run 3: four weeks, day by day (25.12.2026). Report: docs/usertests/run-3.md.
// Script (plans and messages, written before parsing code was read for this run):
// docs/usertests/run-3-script.md. The script is not adjusted to the results.
//
// Simulated time: Monday 4.1.2027 to Sunday 31.1.2027. Every part runs on the simulated clock
// (A3): CommandHandler, the chat, ProactiveMonitor, planner, recap, sky. Seen keys and settings
// live in one UserDefaults suite per person.
//
// Notifications are modelled the way the app works: `rescheduleAll` replaces the pending set
// after every data change and every app start; what was pending when its time comes is
// „delivered". Nothing is re-planned while the app is not used (Ben's silent days). No
// background refresh is simulated (iOS rarely grants it to an app nobody opens).
//
// Gemini: blocked by ModelNetworkGate. With TEST_RUNNER_DONNA_EVAL=1 TEST_RUNNER_RUN3_REAL=1
// only the sentences chosen in the script may pass, through Run2NetworkGuard (max 8, 20 s apart).
// Transcript: TEST_RUNNER_RUN3_LOG=/path/file.log. Machine-readable lines start with N|, M|, R|, S|, C|.

enum Run3Log {
    static var lines: [String] = []
    static func add(_ line: String) { lines.append(line) }
    static func flush() {
        let path = ProcessInfo.processInfo.environment["RUN3_LOG"] ?? (NSTemporaryDirectory() + "persona-run3.log")
        try? (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}

@MainActor
final class PersonaRun3Tests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var defaults: UserDefaults!
    private var suite = ""
    private let cal = Calendar.current
    private let start = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 4))!
    private var simNow = Date()
    private var who = ""
    private var day = 0
    private var pending: [PlannedNotification] = []
    private var logged: Set<UUID> = []
    private var chat: InteractionOrchestrator!
    private static let realSentences: Set<String> = [
        "sorry ich war total weg. hab alles schleifen lassen", "ich weiß nicht wo ich anfangen soll", "können wir das kleiner machen?",
        "bin krank, liege flach. heute geht nichts", "wieder fit, was hab ich verpasst?", "wie war mein monat?",
    ]
    private static var realWanted: Bool { ProcessInfo.processInfo.environment["RUN3_REAL"] == "1" && ModelNetworkGate.isOpen }

    private var handler: CommandHandler { CommandHandler(modelContext: context, now: { [unowned self] in self.simNow }) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func t(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        cal.date(bySettingHour: h, minute: m, second: 0, of: cal.date(byAdding: .day, value: d, to: start)!)!
    }
    private func hm(_ date: Date) -> String { FlexibleTime.clock(date) }
    private var dayName: String {
        let date = t(day, 12)
        return date.formatted(Date.FormatStyle(locale: Locale(identifier: "de_DE")).weekday(.abbreviated).day().month(.twoDigits))
    }
    private func clean(_ s: String) -> String { s.replacingOccurrences(of: "\n", with: " ⏎ ").replacingOccurrences(of: "|", with: "/") }

    override class func setUp() {
        super.setUp()
        Run2NetworkGuard.install(true)
    }
    override class func tearDown() {
        Run2NetworkGuard.allowReal = false
        Run3Log.flush()
        super.tearDown()
    }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        suite = "PersonaRun3-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        DONNAUndoManager.shared.clear()
        AppRouter.shared.subject = nil
        pending = []
        logged = []
        let guarded = await Run2NetworkGuard.works()
        try XCTSkipUnless(guarded, "network guard not active: a real Gemini request could leave the Mac")
    }
    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        Run2NetworkGuard.allowReal = false
        Run3Log.flush()
    }

    // MARK: - Settings of a new user

    private func newUser(wake: Int, wakeMinute: Int = 0, bed: Int, bedMinute: Int = 0) {
        // Briefing on for new users (R1-17), at the waking time (BriefingTime); evening and follow-ups on by default.
        defaults.set(true, forKey: NotificationSettings.briefingEnabledKey)
        defaults.set(t(0, wake, wakeMinute).timeIntervalSinceReferenceDate, forKey: NotificationSettings.briefingTimeKey)
        simNow = t(0, 6, 0).addingTimeInterval(-3600 * 12)
        _ = handler.execute(.setSleepWindow(bedtime: t(0, bed, bedMinute), wakeTime: t(0, wake, wakeMinute)))
        chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { [unowned self] in self.simNow })
    }
    private var settings: NotificationSettings { NotificationSettings(defaults: defaults) }

    // MARK: - Notifications

    private func reschedule() {
        pending = NotificationPlanner.plan(modelContext: context, settings: settings, now: simNow)
    }

    private func buttons(_ item: PlannedNotification) -> String {
        if !item.group.isEmpty { return "Erledigt / In 30 Minuten" }
        if item.occurrenceID != nil, item.id.hasPrefix("due_") { return "Erledigt / Morgen" }
        if item.id.hasPrefix("flexask_") { return item.choices.map(hm).joined(separator: " / ") + " / Morgen nicht" }
        if item.occurrenceID != nil { return "Erledigt / Heute nicht" }
        if item.taskID != nil { return "Erledigt / In 1 Stunde / Morgen" }
        return ""
    }

    /// Everything pending whose time has come, up to `until`.
    private func deliver(until: Date) {
        let due = pending.filter { $0.date > simNow && $0.date <= until }.sorted { $0.date < $1.date }
        for item in due {
            let kind = item.id.split(separator: "_").prefix(2).joined(separator: "_")
            Run3Log.add("N|\(who)|\(day)|\(hm(item.date))|\(kind)|\(clean(item.title))|\(clean(item.body))|\(buttons(item))")
        }
    }

    // MARK: - App

    private func messages() -> [ChatMessage] {
        (try? context.fetch(FetchDescriptor<ChatMessage>(sortBy: [SortDescriptor(\.timestamp)]))) ?? []
    }

    /// New messages from DONNA since the last look: briefing, hints, summaries.
    private func logNewMessages(_ source: String) {
        for m in messages() where !logged.contains(m.id) {
            logged.insert(m.id)
            guard m.role == .assistant else { continue }
            let kind = m.isBriefing ? "briefing" : m.tabRaw.map { "hint@\($0)" } ?? (m.actionsJSON != nil ? "hint" : m.outputType.rawValue)
            let actions = HintPayload(message: m, now: simNow)?.actions.map(\.label).joined(separator: " / ") ?? ""
            Run3Log.add("M|\(who)|\(day)|\(hm(m.timestamp))|\(kind)|\(source)|\(clean(m.content))|\(actions)")
        }
    }

    private func openApp(evening: Bool = false) {
        Run3Log.add("A|\(who)|\(day)|\(hm(simNow))|öffnet die App")
        // As DONNAApp.runProactiveMonitor does on every start (added before the alpha check).
        ReturnFlow.noteOpening(now: simNow, defaults: defaults)
        _ = handler.execute(.purgeOrphanedOccurrences)
        _ = handler.execute(.extendEventSeries)
        _ = handler.execute(.extendRoutineOccurrences)
        let monitor = ProactiveMonitor(now: { [unowned self] in self.simNow }, defaults: defaults)
        monitor.generateMorningBriefingIfDue(modelContext: context)
        monitor.generateWeeklySummaryIfDue(modelContext: context)
        monitor.run(modelContext: context)
        SkyReward.settle(modelContext: context, now: simNow, defaults: defaults)
        logNewMessages("App")
        let occs = all(RoutineOccurrence.self)
        if let q = OpenQuestion.next(in: occs, focus: nil, now: simNow, defaults: defaults) {
            Run3Log.add("Q|\(who)|\(day)|\(hm(simNow))|Routinen-Tab fragt: \(q.kind == .time ? "Wann passt" : "Wie lief") „\(q.occurrence.title)“ (\(hm(q.occurrence.scheduledDate)))")
        }
        let must = MustCard.shown(in: occs, closedOn: "", focus: nil, now: simNow)
        if !must.isEmpty { Run3Log.add("Q|\(who)|\(day)|\(hm(simNow))|Karte „Noch offen für heute“: \(must.map(\.title).joined(separator: ", "))") }
        if let recap = EveningRecap.current(in: occs, closedOn: "", settings: settings, now: simNow) {
            Run3Log.add("R|\(who)|\(day)|\(hm(simNow))|\(clean(recap.text))|offen: \(recap.open.map(\.title).joined(separator: ", "))|noch: \(recap.later.map(\.title).joined(separator: ", "))")
        }
        let state = SkyReward.state(modelContext: context, now: simNow)
        if let waiting = state.waiting {
            let find = SkyReward.open(waiting, modelContext: context, now: simNow, roll: 0.5, pick: 0.5)
            Run3Log.add("F|\(who)|\(day)|\(hm(simNow))|Fund: \(find.map { "\($0.kind.title) (\($0.kind.rarity.title))" } ?? "–") aus \(waiting.stars.count) Sternen")
        }
        _ = handler.execute(.markAssistantMessagesRead)
    }

    private func endOfDay() {
        let state = SkyReward.state(modelContext: context, now: t(day, 23, 59))
        let doneToday = all(RoutineOccurrence.self).filter { $0.status == .completed && cal.isDate($0.completedAt ?? $0.scheduledDate, inSameDayAs: t(day, 12)) }.count
        let finds = SkyReward.finds(modelContext: context).count
        let planned = all(RoutineOccurrence.self).filter { cal.isDate($0.scheduledDate, inSameDayAs: t(day, 12)) && $0.routine?.isActive == true }.count
        Run3Log.add("S|\(who)|\(day)|\(dayName)|geplant \(planned)|erledigt \(doneToday)|Licht \(String(format: "%.2f", state.light))|Woche \(String(format: "%.2f", state.current))|Funde \(finds)")
    }

    // MARK: - Chat, as ChatView drives it

    private func say(_ text: String, confirm: Bool = true) async {
        let before = ModelNetworkGate.blocked + Run2NetworkGuard.blocked
        let sent = Run2NetworkGuard.forwarded
        Run2NetworkGuard.allowReal = Self.realWanted && Self.realSentences.contains(text)
        defer { Run2NetworkGuard.allowReal = false }
        Run3Log.add("C|\(who)|\(day)|\(hm(simNow))|›|\(clean(text))")
        _ = handler.execute(.postUserMessage(content: text, isLocalOnly: chat.staysLocal(text)))
        if chat.phase == .awaitingConsent {
            await chat.answerProposal(text)
        } else {
            let history = Array(messages().filter { $0.tabRaw == nil }.dropLast().suffix(30))
            await chat.process(userInput: text, conversationHistory: history)
        }
        let reachedModel = ModelNetworkGate.blocked + Run2NetworkGuard.blocked > before
        let real = Run2NetworkGuard.forwarded - sent
        var reply: String
        switch chat.phase {
        case .awaitingConsent: reply = "KARTE: " + (chat.currentProposal ?? "–") + (chat.proposalWarning.map { " ⚠︎ \($0)" } ?? "") + (chat.alternative.map { " [Knopf: \($0.label)]" } ?? "")
        case .clarifying:      reply = "FRAGE: " + (chat.currentClarification ?? "–")
        case .blocked:         reply = "BLOCKIERT: " + (chat.currentExplanation ?? "–")
        default:               reply = chat.lastAssistantMessage ?? chat.lastError ?? "(keine Antwort)"
        }
        if !chat.quickReplies.isEmpty { reply += "  ⟨Knöpfe: \(chat.quickReplies.joined(separator: " | "))⟩" }
        let tag = real > 0 ? "echt(\(real))" : reachedModel ? "gemini-nicht-getestet" : "gerät"
        Run3Log.add("C|\(who)|\(day)|\(hm(simNow))|‹ \(tag)|\(clean(reply))")
        persistReply()
        logNewMessages("Chat")
        if confirm, chat.phase == .awaitingConsent {
            chat.confirm()
            Run3Log.add("C|\(who)|\(day)|\(hm(simNow))|[Bestätigen]|\(clean(messages().last?.content ?? "–"))")
            logNewMessages("Chat")
        }
    }

    private func persistReply() {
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

    // MARK: - Routine helpers

    private func occurrence(_ title: String, on d: Int) -> RoutineOccurrence? {
        all(RoutineOccurrence.self).first { $0.routine?.title == title && cal.isDate($0.scheduledDate, inSameDayAs: t(d, 12)) }
    }
    private func complete(_ title: String, minutes: Int? = nil) {
        guard let occ = occurrence(title, on: day), occ.status == .scheduled else {
            Run3Log.add("X|\(who)|\(day)|\(hm(simNow))|wollte „\(title)“ abhaken, aber es gibt heute keinen offenen Eintrag")
            return
        }
        _ = handler.execute(.completeOccurrence(id: occ.id, minutes: minutes))
        Run3Log.add("U|\(who)|\(day)|\(hm(simNow))|hakt „\(title)“ ab\(minutes.map { " (\($0) min)" } ?? "")")
    }
    private func skip(_ title: String, reason: String?) {
        guard let occ = occurrence(title, on: day), occ.status == .scheduled else { return }
        _ = handler.execute(.skipOccurrence(id: occ.id, reason: reason))
        Run3Log.add("U|\(who)|\(day)|\(hm(simNow))|lässt „\(title)“ aus (Grund: \(reason ?? "keiner"))")
    }
    /// „Wenn fällig": the one open entry, if it is due today.
    private func dueToday(_ title: String) -> RoutineOccurrence? {
        all(RoutineOccurrence.self).first { $0.routine?.title == title && $0.status == .scheduled && $0.scheduledDate <= t(day, 23, 59) }
    }

    // MARK: - The day loop

    private struct Step {
        let time: Date
        let run: @MainActor () async -> Void
    }

    private func simulate(days: Int = 28, plan: (Int) -> [(Int, Int, @MainActor () async -> Void)]) async {
        for d in 0..<days {
            day = d
            let steps = plan(d).map { Step(time: t(d, $0.0, $0.1), run: $0.2) }.sorted { $0.time < $1.time }
            for step in steps {
                deliver(until: step.time)
                simNow = step.time
                await step.run()
                reschedule()
            }
            deliver(until: t(d, 23, 59, 59))
            simNow = t(d, 23, 59, 59)
            endOfDay()
        }
    }
    private func t(_ d: Int, _ h: Int, _ m: Int, _ s: Int) -> Date { t(d, h, m).addingTimeInterval(TimeInterval(s)) }

    // MARK: - Hanna

    func testHanna_FourWeeks() async throws {
        who = "Hanna"
        Run3Log.add("")
        Run3Log.add("=== Hanna, 26, gleichmäßig — 4.1. bis 31.1.2027 ===")
        newUser(wake: 7, bed: 23, bedMinute: 30)
        simNow = t(0, 6, 30)
        // Set up in the editor (not through the chat): work, bouldering, four routines, one task.
        for weekday in 0..<5 {
            _ = handler.execute(.createEventSeries(title: "Arbeit", start: t(weekday, 9), end: t(weekday, 17), locked: false, notes: nil, recurrence: .weekly))
        }
        _ = handler.execute(.createEventSeries(title: "Bouldern mit Mia", start: t(3, 19), end: t(3, 21), locked: false, notes: nil, recurrence: .weekly))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Laufen", frequency: .custom, preferredTimeOfDay: t(0, 7, 15), durationMinutes: 30,
                                                                        category: .sport, weekdays: [2, 4, 6], startDate: start)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Lesen", frequency: .daily, preferredTimeOfDay: t(0, 22), durationMinutes: 20, startDate: start)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Schilddrüsentablette", frequency: .daily, preferredTimeOfDay: t(0, 7, 5), durationMinutes: 5,
                                                                        startDate: start, kind: .must)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Bettwäsche wechseln", frequency: .custom, durationMinutes: 20,
                                                                        intervalDays: 14, startDate: start, kind: .due)))
        _ = handler.execute(.createTask(title: "Steuerunterlagen sortieren", dueDate: t(2, 18), priority: .none, dueTimeIncluded: true))
        DONNAUndoManager.shared.clear()
        reschedule()
        var dueDone = 0
        var dueMoved = false
        let steuer = { [unowned self] in self.all(DONNATask.self).first { $0.title == "Steuerunterlagen sortieren" }?.id }

        await simulate { [unowned self] d in
            let weekday = self.cal.component(.weekday, from: self.t(d, 12)) // 1 = Sunday
            let isWorkday = (2...6).contains(weekday)
            let sick = (18...20).contains(d)
            var steps: [(Int, Int, @MainActor () async -> Void)] = []
            // Pill
            let pill: (Int, Int) = d == 19 ? (11, 0) : d == 20 ? (9, 0) : (7, 10)
            steps.append((pill.0, pill.1, { self.complete("Schilddrüsentablette") }))
            // Laufen
            let runs: Set<Int> = [0, 2, 4, 7, 11, 14, 16, 21, 25]
            if runs.contains(d) { steps.append((7, 50, { self.complete("Laufen") })) }
            // Reading: Tuesdays and Saturdays open, sick days skipped.
            if sick {
                steps.append((21, 30, { self.skip("Lesen", reason: "Keine Kraft") }))
            } else if ![3, 7].contains(weekday) {
                steps.append((22, 25, { self.complete("Lesen") }))
            }
            if d == 18 { steps.append((21, 31, { self.skip("Laufen", reason: "Keine Kraft") })) }
            // Bed linen when due: done; the second time „Morgen" first.
            steps.append((19, 0, {
                guard let occ = self.dueToday("Bettwäsche wechseln") else { return }
                if dueDone == 1, !dueMoved {
                    dueMoved = true
                    _ = self.handler.execute(.rescheduleOccurrence(id: occ.id, newDate: NotificationActionHandler.dayAfter(occ, now: self.simNow)))
                    Run3Log.add("U|Hanna|\(d)|19:00|tippt „Morgen“ bei „Bettwäsche wechseln“")
                } else {
                    _ = self.handler.execute(.completeOccurrence(id: occ.id))
                    dueDone += 1
                    Run3Log.add("U|Hanna|\(d)|19:00|hakt „Bettwäsche wechseln“ ab")
                }
            }))
            // Opens the app three times a day.
            steps.append((7, 30, { self.openApp() }))
            steps.append((12, 30, { self.openApp() }))
            steps.append((20, 45, {
                self.openApp(evening: true)
                // Recap on workdays: the open ones are answered as in the script.
                guard isWorkday, let recap = EveningRecap.current(in: self.all(RoutineOccurrence.self), closedOn: "", settings: self.settings, now: self.simNow) else { return }
                for occ in recap.open {
                    if occ.title == "Laufen", d == 9 { self.skip("Laufen", reason: "Keine Zeit") }
                }
            }))
            // Task reminder: „In 1 Stunde", then „Morgen", done on Thursday.
            if d == 2 {
                steps.append((17, 31, { if let id = steuer() { NotificationActionHandler.applyTask(action: TaskLater.laterAction, taskID: id, modelContext: self.context, now: self.simNow, defaults: self.defaults); Run3Log.add("U|Hanna|2|17:31|tippt „In 1 Stunde“ bei „Steuerunterlagen sortieren“") } }))
                steps.append((18, 32, { if let id = steuer() { NotificationActionHandler.applyTask(action: TaskLater.tomorrowAction, taskID: id, modelContext: self.context, now: self.simNow, defaults: self.defaults); Run3Log.add("U|Hanna|2|18:32|tippt „Morgen“ bei „Steuerunterlagen sortieren“") } }))
            }
            if d == 3 { steps.append((19, 30, { if let id = steuer() { _ = self.handler.execute(.completeTask(id: id)); Run3Log.add("U|Hanna|3|19:30|hakt „Steuerunterlagen sortieren“ ab") } })) }
            // Messages
            let says: [Int: [(Int, Int, String)]] = [
                0: [(7, 35, "was steht heute an"), (20, 50, "zahnarzt am dienstag nächste woche 16:30")],
                1: [(12, 35, "kannst du mich morgen um 18 uhr an die steuer erinnern")],
                2: [(20, 50, "heute laufen hat gut getan")],
                4: [(12, 40, "am samstag essen mit papa 19 uhr"), (12, 41, "am samstag essen mit papa 19 uhr")],
                6: [(18, 0, "wochenrückblick")],
                8: [(7, 40, "zahnarzt ist heute oder?")],
                9: [(20, 50, "ich hab heute keine lust zu laufen")],
                10: [(12, 35, "verschieb bouldern auf freitag")],
                13: [(18, 0, "können wir die woche durchgehen")],
                18: [(20, 50, "ich glaub ich werd krank")],
                19: [(11, 0, "bin krank, liege flach. heute geht nichts")],
                20: [(9, 10, "immer noch krank")],
                21: [(7, 35, "wieder fit, was hab ich verpasst?")],
                23: [(20, 50, "lösch das laufen heute")],
                27: [(18, 0, "wie war mein monat?")],
            ]
            for (h, m, text) in says[d] ?? [] { steps.append((h, m, { await self.say(text) })) }
            return steps
        }
        Run3Log.add("Hanna: \(all(CalendarEvent.self).filter { $0.title.lowercased().contains("papa") }.count) × „Essen mit Papa“, \(all(DONNATask.self).count) Aufgaben, Zahnarzt: \(all(CalendarEvent.self).filter { $0.title.lowercased().contains("zahnarzt") }.map { $0.startTime.formatted() })")
    }

    // MARK: - Ben

    func testBen_FourWeeks() async throws {
        who = "Ben"
        Run3Log.add("")
        Run3Log.add("=== Ben, 22, eifrig, Einbruch, Rückkehr — 4.1. bis 31.1.2027 ===")
        newUser(wake: 8, wakeMinute: 30, bed: 0, bedMinute: 30)
        simNow = t(0, 8, 50)
        for weekday in [0, 2] {
            _ = handler.execute(.createEventSeries(title: "Vorlesung", start: t(weekday, 10), end: t(weekday, 12), locked: false, notes: nil, recurrence: .weekly))
        }
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Gym", frequency: .custom, preferredTimeOfDay: t(0, 17), durationMinutes: 75,
                                                                        category: .sport, weekdays: [2, 4, 6], startDate: start)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Lernen", frequency: .weekdays, preferredTimeOfDay: t(0, 14), durationMinutes: 120,
                                                                        category: .learning, startDate: start)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Meditieren", frequency: .daily, preferredTimeOfDay: t(0, 9), durationMinutes: 10, startDate: start)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Lesen", frequency: .daily, preferredTimeOfDay: t(0, 23), durationMinutes: 30, startDate: start)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Vitamine", frequency: .daily, preferredTimeOfDay: t(0, 9, 15), durationMinutes: 5,
                                                                        startDate: start, kind: .must)))
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Wohnung saugen", frequency: .custom, durationMinutes: 30,
                                                                        intervalDays: 7, startDate: start, kind: .due)))
        DONNAUndoManager.shared.clear()
        reschedule()

        await simulate { [unowned self] d in
            let weekday = self.cal.component(.weekday, from: self.t(d, 12))
            let silent = (11...20).contains(d)
            var steps: [(Int, Int, @MainActor () async -> Void)] = []
            @MainActor func done(_ title: String, _ h: Int, _ m: Int, minutes: Int? = nil) { steps.append((h, m, { self.complete(title, minutes: minutes) })) }
            switch d {
            case 0...6:
                done("Vitamine", 9, 16); done("Meditieren", 9, 11)
                if (2...6).contains(weekday) { done("Lernen", 16, 5) }
                if [2, 4, 6].contains(weekday) { done("Gym", 18, 20) }
                if weekday != 7 { done("Lesen", 23, 35) }
                steps.append((12, 0, { if let occ = self.dueToday("Wohnung saugen") { _ = self.handler.execute(.completeOccurrence(id: occ.id)); Run3Log.add("U|Ben|\(d)|12:00|hakt „Wohnung saugen“ ab") } }))
            case 7: done("Gym", 18, 20); done("Vitamine", 9, 40); done("Meditieren", 9, 41)
            case 8: done("Vitamine", 10, 0)
            case 9: done("Gym", 18, 20)
            case 21: done("Vitamine", 13, 12)
            case 22...27:
                done("Vitamine", 9, 30)
                if d == 23 { done("Gym", 18, 25) }
                if d == 24 { done("Lernen", 15, 0, minutes: 30) }
            default: break
            }
            if d <= 6 { [(9, 5), (14, 0), (18, 30), (22, 0)].forEach { h, m in steps.append((h, m, { self.openApp() })) } }
            else if d <= 10 { [(9, 30), (22, 0)].forEach { h, m in steps.append((h, m, { self.openApp() })) } }
            else if d == 21 { steps.append((13, 0, { self.openApp() })) }
            else if d > 21 { [(9, 25), (18, 30)].forEach { h, m in steps.append((h, m, { self.openApp() })) } }
            _ = silent
            let says: [Int: [(Int, Int, String)]] = [
                0: [(9, 6, "hi! ich will dieses jahr endlich organisiert sein"), (9, 10, "was steht heute an")],
                1: [(18, 31, "gym war mega heute")],
                2: [(14, 5, "kannst du das lernen heute auf 15 uhr schieben")],
                4: [(22, 1, "party bei jonas samstag 21 uhr")],
                6: [(12, 0, "wochenrückblick")],
                8: [(23, 30, "heute nichts geschafft")],
                9: [(14, 10, "lernen fällt heute aus")],
                21: [(13, 2, "sorry ich war total weg. hab alles schleifen lassen"), (13, 4, "ich weiß nicht wo ich anfangen soll"),
                     (13, 6, "können wir das kleiner machen?"), (13, 8, "nur noch gym und vitamine"), (13, 10, "was steht heute an")],
                23: [(18, 31, "war heute beim gym 🙂")],
                24: [(15, 1, "hab 30 min gelernt")],
                27: [(12, 0, "wochenrückblick")],
            ]
            for (h, m, text) in says[d] ?? [] { steps.append((h, m, { await self.say(text) })) }
            return steps
        }
        Run3Log.add("Ben: aktive Routinen am Ende: \(all(Routine.self).filter(\.isActive).map(\.title))")
    }
}
