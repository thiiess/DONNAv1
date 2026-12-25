import Foundation
import SwiftData

// MARK: - OrchestratorPhase

enum OrchestratorPhase: String {
    case idle
    case interpreting
    case clarifying
    case proposing
    case awaitingConsent = "awaiting_consent"
    case executing
    case blocked
}

// MARK: - InteractionOrchestrator

@MainActor
@Observable
final class InteractionOrchestrator {

    // MARK: - Observable state

    var phase: OrchestratorPhase = .idle

    /// Human-readable proposal text shown in ProposalCard.
    var currentProposal: String?

    /// Clarification question from the AI.
    var currentClarification: String?

    /// Explanation of a conflict or block.
    var currentExplanation: String?

    /// Raw JSON string from the AI's [PROPOSAL_DATA] block.
    var pendingProposalJSON: String?

    /// Shown on the card when a written answer to the proposal was not understood.
    var proposalNote: String?

    /// The model's new routine, after it became a change of the one that exists.
    private var replacedProposalJSON: String?

    /// What was entered last; „Freitag ist der 18.12." right afterwards corrects it.
    private(set) var lastCreated: (subject: ChatSubject, at: Date)?
    private static let correctionWindow: TimeInterval = 30 * 60

    /// The open proposal was already answered in writing; the exchange cannot be taken back as one.
    private var wasRevised = false

    /// „Welche Schicht meinst du?" is waiting for an answer (SwapTalk).
    private var pendingSwap: SwapTalk.Pending?
    /// „Was ist nächste Woche?" is waiting for an answer (TaskTalk).
    private var pendingTaskWeek: String?
    /// „Welchen Eintrag meinst du?" is waiting for an answer (EntryTalk.find).
    private var pendingEntryChoice: (text: String, options: [EntryTalk.Entry])?
    /// „Den 31.2. gibt es nicht": the sentence waits for the right day.
    private var pendingBadDate: (text: String, bad: String)?

    /// True while the proposal card shows its inline „Ändern" editor.
    var isEditingProposal = false

    /// Human-readable error for the last failed operation.
    var lastError: String?

    /// Last assistant interpretation / fallback message.
    var lastAssistantMessage: String?

    /// Suggested answers shown above the composer (weekly check-in).
    var quickReplies: [String] = []
    /// The sentence whose Gemini request failed for a passing reason (timeout, no network, overload):
    /// „Nochmal versuchen" sends it again with one tap.
    private(set) var retryText: String?
    static let retryLabel = "Nochmal versuchen"

    /// A failure that may be gone in a moment; a missing or wrong key or the daily limit are not.
    static func isPassing(_ error: Error) -> Bool {
        if let urlError = error as? URLError { return urlError.code != .cancelled }
        guard let ae = error as? AssistantError else { return false }
        switch ae {
        case .networkError, .offline: return true
        case .apiError(let code, _): return code == 503 || code >= 500 || (code == 429 && !GeminiQuota.isDailyLimit(ae))
        default: return false
        }
    }

    /// After a failed request: one tap sends the same sentence again, if the reason may pass.
    func offerRetry(after error: Error, for input: String) {
        guard Self.isPassing(error) else { return }
        retryText = input
        quickReplies = [Self.retryLabel]
    }

    /// The sentence to send again when the user tapped „Nochmal versuchen", otherwise nil.
    func retry(for text: String) -> String? {
        text == Self.retryLabel ? retryText : nil
    }
    /// While choosing what stays after days away: the routines chosen so far.
    var returnPick: [UUID]?

    /// The last answer names events or routines and must not reach Gemini's history.
    private(set) var lastReplyIsLocalOnly = false

    /// The running weekly check-in, if any.
    private(set) var checkIn: CheckInState? {
        didSet { if persistsCheckIn { CheckInState.save(checkIn) } }
    }
    private let persistsCheckIn: Bool

    /// The running conversation about new routines, if any.
    private(set) var routineSetup: RoutineSetupState? {
        didSet { if persistsCheckIn { RoutineSetupState.save(routineSetup) } }
    }
    private var isInDialog: Bool { checkIn != nil || routineSetup != nil }

    // MARK: - Dependencies

    private let modelContext: ModelContext
    /// The current time. Tests pass a fixed clock; everything the chat reads or plans uses it.
    let now: () -> Date
    private let contextBuilder = ContextBuilder()
    private let assistantClient = InternalAssistantClient()
    private let researchClient = ExternalResearchClient()
    private let parser = ResponseParser()

    // MARK: - Init

    init(modelContext: ModelContext, persistsCheckIn: Bool = !TestEnvironment.isRunningTests, now: @escaping () -> Date = Date.init) {
        self.modelContext = modelContext
        self.now = now
        self.persistsCheckIn = persistsCheckIn
        // Resume after a tab switch — unless the chat was cleared in the meantime.
        if persistsCheckIn, let saved = CheckInState.load(now: now()),
           ((try? modelContext.fetchCount(FetchDescriptor<ChatMessage>())) ?? 0) > 0 {
            checkIn = saved
            quickReplies = WeeklyCheckIn.quickReplies(for: saved, modelContext: modelContext, now: now())
        } else if persistsCheckIn, let saved = RoutineSetupState.load(), let wish = saved.queue.first,
                  ((try? modelContext.fetchCount(FetchDescriptor<ChatMessage>())) ?? 0) > 0 {
            routineSetup = saved
            quickReplies = RoutineSetup.quickReplies(for: wish)
        }
    }

    /// The question is being asked again: an open proposal no longer applies.
    func dropOpenReply() {
        clearTransientState()
        phase = .idle
    }

    /// The user's last message, if taking it back changes nothing but the chat: DONNA has
    /// answered at most once and nothing was carried out since.
    func retractable(in messages: [ChatMessage]) -> (question: ChatMessage, canRegenerate: Bool)? {
        guard !isInDialog, !wasRevised, let index = messages.lastIndex(where: { $0.role == .user }) else { return nil }
        let question = messages[index], replies = messages[(index + 1)...]
        guard replies.count <= 1 || (replies.count == 2 && replies.last?.content == Self.rejected), replies.allSatisfy({ $0.actionsJSON == nil }) else { return nil }
        // Answers from the device would be the same again.
        let fromModel = replies.first.map { !$0.isLocalOnly } == true && AppHelpAnswers.detect(question.content) == nil
        return (question, fromModel && phase != .awaitingConsent)
    }

    // MARK: - Main processing pipeline

    func process(userInput: String, conversationHistory: [ChatMessage] = []) async {
        clearTransientState()
        retryText = nil
        wasRevised = false
        phase = .interpreting

        // Messages that speak of wanting to die get a fixed pointer to real help,
        // never a calendar proposal. Checked before everything else.
        if CrisisSupport.detect(userInput) {
            checkIn = nil
            routineSetup = nil
            lastAssistantMessage = CrisisSupport.answer
            lastReplyIsLocalOnly = true
            phase = .idle
            return
        }

        // Medicine (R2-09), data (R2-03, R2-21) and text size (R2-19): fixed answers from the device,
        // before anything could read the sentence as an entry, and never a model's.
        if let topic = AppHelpAnswers.detect(userInput), [.medicine, .privacy, .forgetMe, .textSize].contains(topic) {
            checkIn = nil
            lastAssistantMessage = AppHelpAnswers.answer(topic)
            lastReplyIsLocalOnly = true
            phase = .idle
            return
        }

        // Coming back (run 3, R3-06): choosing what stays this week, then one card.
        let choosing = returnPick != nil || conversationHistory.last.map(ReturnFlow.isOffer) == true
        let pickedSoFar = returnPick ?? []
        if choosing {
            let kept = returnPick ?? []
            switch ReturnFlow.read(userInput, modelContext: modelContext) {
            case .keep(let routine):
                let now = kept.contains(routine.id) ? kept : kept + [routine.id]
                returnPick = now
                lastAssistantMessage = "„\(routine.title)“ bleibt. Noch etwas? \(ReturnFlow.more)"
                quickReplies = ReturnFlow.buttons(modelContext: modelContext, besides: now)
                lastReplyIsLocalOnly = true
                phase = .idle
                return
            case .only(let routines):
                returnPick = nil
                return finishReturn(kept: routines.map(\.id))
            case .finish:
                returnPick = nil
                return finishReturn(kept: kept)
            case .leaveAll:
                returnPick = nil
                lastAssistantMessage = ReturnFlow.leaveAllText
                lastReplyIsLocalOnly = true
                phase = .idle
                return
            case .unrelated:
                returnPick = nil
            }
        }
        // „sorry ich war total weg", „ich weiß nicht wo ich anfangen soll": warm, on the device (R3-18).
        if let warm = ReturnFlow.warm(userInput) {
            // The question stands already: only the warm line, not the whole question again.
            lastAssistantMessage = ReturnFlow.warmAnswer(warm, modelContext: modelContext, asked: choosing)
            if ReturnFlow.offer(modelContext: modelContext) != nil {
                returnPick = choosing ? pickedSoFar : []
                quickReplies = ReturnFlow.buttons(modelContext: modelContext, besides: returnPick ?? [])
            }
            lastReplyIsLocalOnly = true
            phase = .idle
            return
        }

        // Weekly check-in (B4): fixed steps, on-device. Anything clearly unrelated leaves it.
        let offered = conversationHistory.last.map(ProactiveMonitor.isWeeklySummary) == true
        if WeeklyCheckIn.isStart(userInput) || (offered && WeeklyCheckIn.isYes(userInput)) {
            apply(WeeklyCheckIn.start(modelContext: modelContext, now: now()))
            return
        }
        if offered, WeeklyCheckIn.isLater(userInput) || WeeklyCheckIn.isNo(userInput) {
            lastAssistantMessage = "Alles klar."
            phase = .idle
            return
        }
        // A check-in nobody answered for hours is over: it must not swallow tomorrow's sentences.
        if let state = checkIn, now().timeIntervalSince(state.savedAt) >= WeeklyCheckIn.idleLimit { checkIn = nil }
        if let state = routineSetup, now().timeIntervalSince(state.savedAt) >= 24 * 3600 { routineSetup = nil }
        if let state = checkIn {
            if !WeeklyCheckIn.isUnrelated(userInput) {
                apply(WeeklyCheckIn.answer(userInput, state: state, modelContext: modelContext, now: now()))
                return
            }
            checkIn = nil
        }

        // Setting up routines by talking.
        if let state = routineSetup {
            if RoutineSetup.isLater(userInput) {
                routineSetup = nil
                lastAssistantMessage = "Kein Problem. Mit „\(RoutineSetup.startLabel)“ geht es jederzeit weiter."
                lastReplyIsLocalOnly = true
                phase = .idle
                return
            }
            if !RoutineSetup.isUnrelated(userInput) {
                await continueSetup(userInput, state: state)
                return
            }
            routineSetup = nil
        }
        // „doch nicht", „mach das rückgängig": name the last change and ask once (R1-06).
        if UndoTalk.isTakeBack(userInput) {
            pendingSwap = nil
            pendingTaskWeek = nil
            pendingEntryChoice = nil
            let undo = DONNAUndoManager.shared
            // „kino doch nicht": about that entry, never about whatever changed last (R2-05).
            let named = UndoTalk.named(in: userInput)
            if !named.isEmpty, !(undo.canUndo && UndoTalk.label(undo.actionLabel, concerns: named)) {
                return takeBack(named: named, text: userInput)
            }
            let reply = UndoTalk.offer(label: undo.canUndo ? undo.actionLabel ?? "die letzte Änderung" : nil, revision: undo.revision)
            if let json = reply.json { return offer(reply.text, json) }
            lastAssistantMessage = reply.text
            lastReplyIsLocalOnly = true
            phase = .idle
            return
        }

        // Answers to DONNA's own short questions from the last turn.
        if let choice = pendingEntryChoice {
            pendingEntryChoice = nil
            if let entry = EntryTalk.pick(userInput, from: choice.options, now: now()) {
                if await answerEntry(choice.text, entry: entry, chosen: true) { return }
            }
        }
        if let bad = pendingBadDate {
            pendingBadDate = nil
            // „der 28.2." after „Den 31.2. gibt es nicht": the first sentence with the right day.
            if userInput.split(separator: " ").count <= 4, let day = DayWords.hits(in: userInput, now: now()).first?.day,
               DayWords.impossibleDate(in: userInput, now: now()) == nil {
                let f = DateFormatter()
                f.dateFormat = "d.M."
                return await process(userInput: bad.text.replacingOccurrences(of: bad.bad, with: f.string(from: day)), conversationHistory: conversationHistory)
            }
        }
        // „termin am 31.2.": that day does not exist. Asked before anything reads the sentence (R2-01).
        if let bad = DayWords.impossibleDate(in: userInput, now: now()) {
            pendingBadDate = (userInput, bad)
            currentClarification = "Den \(bad) gibt es nicht. Welcher Tag ist gemeint?"
            lastReplyIsLocalOnly = true
            phase = .clarifying
            return
        }
        // „schlafen 8-15 morgen": the usual sleep window, never an appointment (R2-07, R2-20).
        if let sleep = SleepTalk.proposal(in: userInput, modelContext: modelContext) {
            guard !sleep.json.isEmpty else {
                lastAssistantMessage = sleep.text
                lastReplyIsLocalOnly = true
                phase = .idle
                return
            }
            return offer(sleep.text, sleep.json)
        }
        if let pending = pendingSwap {
            pendingSwap = nil
            if let reading = SwapTalk.resolve(userInput, pending: pending, modelContext: modelContext, now: now()) { return show(reading) }
        }
        if let week = pendingTaskWeek {
            pendingTaskWeek = nil
            if !OverviewAnswers.isQuestion(userInput), case .task(let text, let json)? = TaskTalk.read(userInput + " " + week, now: now()) {
                return offer(text, json)
            }
        }
        if let place = placeProposal(userInput) {
            offer(place.text, place.json)
            return
        }
        if await handleCorrection(userInput) { return }

        // „Morgen Sport von 17-19 Uhr" is about that day only.
        if AppRouter.shared.subject == nil, let once = RoutineTalk.once(in: userInput, modelContext: modelContext, now: now()) {
            offer(once.text, once.json)
            return
        }
        // „Mach mal Sport jeden 2. Tag" changes the routine that is there.
        if AppRouter.shared.subject == nil, let change = RoutineTalk.change(in: userInput, modelContext: modelContext, now: now()) {
            offer(change.text, change.json)
            return
        }
        if RoutineSetup.isStart(userInput) {
            apply(RoutineSetup.start(RoutineSetup.pendingWishes, modelContext: modelContext))
            return
        }
        if AppRouter.shared.subject == nil, let wish = RoutineSetup.wish(in: userInput) {
            apply(RoutineSetup.start([wish], modelContext: modelContext))
            return
        }

        // „Merk dir, dass …" is an order, so it is carried out at once, on the device.
        if let fact = MemoryNote.fact(in: userInput) {
            let saved = handler().execute(.rememberNotes([MemoryNote(kind: .fact, answer: fact, text: fact)]))
            if case .success = saved {
                lastAssistantMessage = "Gemerkt: \(fact). Ansehen und löschen kannst du das in den Einstellungen unter „Was DONNA weiß“."
            } else {
                lastAssistantMessage = "Das konnte ich gerade nicht speichern."
            }
            lastReplyIsLocalOnly = true
            phase = .idle
            return
        }

        // „hab do doch keine schicht, dafür fr 15-20": one entry moves to another day (R1-03).
        if AppRouter.shared.subject == nil, let swap = SwapTalk.read(userInput, modelContext: modelContext, now: now()) { return show(swap) }

        // Changing an existing entry: the one chosen with „DONNA fragen", or one named in the text.
        if await handleEntryTalk(userInput) { return }

        // „erinner mich morgen um 9 an …", also in the polite form: a task with a time (before run 3).
        if AppRouter.shared.subject == nil,
           let reminder = ReminderTalk.read(userInput, now: now()) ?? Politeness.unwrapped(userInput).flatMap({ ReminderTalk.read($0, now: now()) }) {
            // An open task with the same name gets the reminder, no second task (run 3, R3-07).
            if let existing = ReminderTalk.forOpenTask(reminder.json, modelContext: modelContext, now: now()) {
                guard !existing.json.isEmpty else {
                    lastAssistantMessage = existing.text
                    lastReplyIsLocalOnly = true
                    phase = .idle
                    return
                }
                return offer(existing.text, existing.json)
            }
            return offer(reminder.text, reminder.json)
        }

        // „irgendwann nächste woche steuer": a task for that week, read on the device (R1-01).
        switch AppRouter.shared.subject == nil ? TaskTalk.read(userInput, now: now()) : nil {
        case .task(let text, let json)?:
            return offer(text, json)
        case .askWhat(let week)?:
            let said = week.replacingOccurrences(of: "woche", with: "Woche")
            pendingTaskWeek = week
            currentClarification = "Was ist \(said)? Ich kann dir sagen, was ansteht, oder etwas eintragen, zum Beispiel „\(said) Steuer“."
            quickReplies = ["Was steht \(said) an?"]
            lastReplyIsLocalOnly = true
            phase = .clarifying
            return
        case nil:
            break
        }

        if let question = Ambiguity.question(in: userInput, modelContext: modelContext) {
            currentClarification = question
            quickReplies = Ambiguity.options
            phase = .clarifying
            return
        }

        // „zahnarzt mi 8:30", „geschenk für lea bis samstag", or several at once: read on the device.
        if AppRouter.shared.subject == nil, let reading = SimpleEntry.read(userInput, now: now()) {
            return offer(items: reading.items.map(SimpleEntry.json), unread: reading.unread)
        }
        // „Können Sie mich bitte …": without the polite wrapping, if the rest reads completely (R2-08).
        if AppRouter.shared.subject == nil, let plain = Politeness.unwrapped(userInput) {
            if let reading = SimpleEntry.read(plain, now: now()), reading.unread.isEmpty {
                return offer(items: reading.items.map(SimpleEntry.json), unread: [])
            }
            if case .task(let text, let json)? = TaskTalk.read(plain, now: now()) { return offer(text, json) }
        }

        // „was hab ich verpasst?": what is still open, from the device (run 3, R3-17).
        if MissedAnswer.isQuestion(userInput) {
            let reply = MissedAnswer.answer(modelContext: modelContext, now: now())
            lastAssistantMessage = reply.text
            quickReplies = reply.quickReplies
            lastReplyIsLocalOnly = true
            phase = .idle
            return
        }

        // What DONNA remembers is answered from the device, like the overviews.
        if MemoryNote.isQuestion(userInput) {
            lastAssistantMessage = MemoryNote.answer(to: userInput, in: modelContext)
            lastReplyIsLocalOnly = true
            phase = .idle
            return
        }

        // Overview questions ("Was steht diese Woche an?") are answered on-device:
        // Gemini only ever sees an anonymised 12-hour window and no titles.
        if let overview = OverviewAnswers.detect(userInput) {
            lastAssistantMessage = OverviewAnswers.answer(overview, modelContext: modelContext, now: now())
            lastReplyIsLocalOnly = true
            phase = .idle
            return
        }

        // Questions about DONNA itself get fixed, verified answers: a language model
        // would otherwise guess about features, bugs or privacy (Bloom, Kap. 7.4).
        if let topic = AppHelpAnswers.detect(userInput) {
            lastAssistantMessage = AppHelpAnswers.answer(topic)
            lastReplyIsLocalOnly = true
            phase = .idle
            return
        }

        let events       = (try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []
        let occurrences  = (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []
        let sleepWindows = (try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []
        let modes        = (try? modelContext.fetch(FetchDescriptor<ContextMode>())) ?? []
        let activeMode   = modes.first(where: { $0.isActive })
        let recoveryKey  = CommandHandler.recoveryKey(for: now())
        let isRecovery   = ((try? modelContext.fetch(FetchDescriptor<Preference>())) ?? []).contains { $0.key == recoveryKey }

        guard let contextJSON = contextBuilder.buildJSON(
            userText: userInput,
            systemPhase: aiPhase(for: phase),
            events: events,
            occurrences: occurrences,
            sleepWindows: sleepWindows,
            activeContextMode: activeMode,
            isRecoveryDay: isRecovery
        ) else {
            fail("Kontext konnte nicht erstellt werden.")
            return
        }

        let rawResponse: String
        let budgetStart = GeminiBudget.sent
        do {
            rawResponse = try await assistantClient.send(
                contextJSON: contextJSON,
                userMessage: userInput,
                conversationHistory: conversationHistory
            )
        } catch {
            // Stop button (V2-S4): cancelling the Swift.Task cancels the URLSession request.
            if Swift.Task.isCancelled || (error as? URLError)?.code == .cancelled {
                lastAssistantMessage = "Abgebrochen."
                phase = .idle
                return
            }
            var msg = error.localizedDescription
            #if DEBUG
            if let ae = error as? AssistantError, case .apiError(let code, _) = ae {
                msg += " [Debug: \(code) Gemini]"
            } else {
                msg += " [Debug: \(error)]"
            }
            #endif
            fail(msg)
            offerRetry(after: error, for: userInput)
            return
        }

        #if DEBUG
        print("[DEBUG] InteractionOrchestrator: raw Gemini response before parse:\n---\n\(rawResponse)\n---")
        #endif

        let parsed: ParsedAIResponse
        do {
            parsed = try parser.parse(rawResponse)
        } catch {
            var msg = "Das habe ich leider nicht verstanden. Bitte versuche es noch einmal."
            #if DEBUG
            msg += " [Debug: parse error — \(error)]"
            #endif
            fail(msg)
            return
        }

        // B2 tone check: on-device classifier (Mac with Apple Intelligence only); a flagged
        // reply is rewritten by Gemini. Any failure keeps the original text.
        var reviewed = parsed
        if !Swift.Task.isCancelled, GeminiBudget.sent - budgetStart < GeminiBudget.perSentence, await ToneFilter.hasPressure(parsed.content),
           let gentle = try? await assistantClient.rewriteGently(parsed.content) {
            #if DEBUG
            print("[DEBUG] ToneFilter: rewrote \"\(parsed.content)\" -> \"\(gentle)\"")
            #endif
            reviewed = ParsedAIResponse(outputType: parsed.outputType, content: gentle, proposalJSON: parsed.proposalJSON, options: parsed.options)
        }

        // An answer to a question belongs to what was said before; anything else stands alone.
        let answersQuestion = conversationHistory.last.map { $0.role == .assistant && $0.outputType == .clarification } == true
        let said = (answersQuestion ? conversationHistory.filter { $0.role == .user }.suffix(2).map(\.content) : []) + [userInput]
        if let json = reviewed.proposalJSON, let data = Self.object(json), Ambiguity.isTimeInvented(data, said: said) {
            currentClarification = "Um wie viel Uhr soll „\(data["title"] as? String ?? "der Termin")“ sein?"
            phase = .clarifying
            return
        }
        applyResponse(reviewed, to: said.joined(separator: ". "))
    }

    // MARK: - Consent lifecycle

    /// User confirmed a proposal — parse the JSON, build DONNACommand, execute.
    func confirm() {
        guard phase == .awaitingConsent else { return }
        // The card has named the overlap already, so it is not asked about again (R2-11).
        // Read while the card is still open: the warning needs it.
        let wasTold = proposalWarning != nil
        isEditingProposal = false
        AppRouter.shared.subject = nil
        phase = .executing

        guard let jsonStr = pendingProposalJSON else {
            persistSystemMessage("Vorschlag konnte nicht ausgeführt werden – Aktionsdaten fehlen.")
            phase = .idle
            continueCheckIn(accepted: false)
            return
        }

        // Taking back: only the change the card named, and only if nothing came after it.
        if let revision = UndoTalk.revision(in: jsonStr) {
            let undo = DONNAUndoManager.shared
            let label = undo.actionLabel ?? "die letzte Änderung"
            if revision == undo.revision, undo.canUndo, case .success = handler().execute(.undo) {
                persistSystemMessage("Zurückgenommen: \(label). Es ist wieder wie vorher.", isPrivate: true)
            } else {
                persistSystemMessage("Inzwischen hat sich etwas anderes geändert. Das nehme ich lieber nicht zurück.", isPrivate: true)
            }
            lastCreated = nil
            phase = .idle
            return
        }

        guard let command = buildCommand(from: jsonStr) else {
            persistSystemMessage("Aktion konnte nicht verarbeitet werden – unbekanntes Format.")
            phase = .idle
            continueCheckIn(accepted: false)
            return
        }

        // The card offered to count it as the routine; asking again would be nagging.
        let declinedSame = command.isNewEvent && alternative != nil
        let handler = handler()
        let result = handler.execute(command)
        var succeeded = false
        switch result {
        case .success(let warning):
            succeeded = true
            rememberCreated(command)
            if declinedSame, let new = (try? modelContext.fetch(FetchDescriptor<CalendarEvent>()))?.max(by: { $0.createdAt < $1.createdAt }) {
                ProactiveMonitor(now: now).markSeen("same_\(new.id.uuidString)")
            }
            if let warning, !wasTold {
                // Soft conflict: the event exists, but the user gets the last word on it.
                persistSystemMessage("Erledigt. \(warning) Soll ich ihn so lassen oder verschieben?")
            } else if case .startRecoveryDay = command {
                // A recovery day asks nothing more, not even about moving things (run 3, R3-15).
                persistSystemMessage("Erledigt. Heute ist alles freiwillig, feste Termine bleiben.")
            } else {
                persistSystemMessage("Erledigt.")
            }
        case .blocked(let reason):
            // Sleep hours are the user's own rule: ask once more instead of refusing.
            if let again = allowingSleepHours(jsonStr) {
                pendingProposalJSON = again
                currentProposal = reason + " Trotzdem eintragen?"
                persistSystemMessage(currentProposal ?? "")
                phase = .awaitingConsent
                return
            }
            currentExplanation = reason
            phase = .blocked
            return
        case .failure(let error):
            lastError = error.localizedDescription
            persistSystemMessage("Fehler: \(error.localizedDescription)")
        }
        phase = .idle
        continueCheckIn(accepted: succeeded)
    }

    /// The same proposal with the user's permission for the sleep hours. nil if it is not an
    /// event or was already allowed.
    private func allowingSleepHours(_ json: String) -> String? {
        if let batch = SimpleEntry.batch(in: json) {
            let items = batch.items.map { allowingSleepHours($0) ?? $0 }
            return items == batch.items ? nil : SimpleEntry.batchJSON(items: items, unread: batch.unread)
        }
        guard var data = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              ["createEvent", "updateEvent"].contains(data["type"] as? String ?? ""), data["allowSleepHours"] == nil else { return nil }
        data["allowSleepHours"] = true
        return (try? JSONSerialization.data(withJSONObject: data, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) }
    }

    // MARK: - Correcting what was just entered

    private func rememberCreated(_ command: DONNACommand) {
        switch command {
        case .createEvent:
            lastCreated = (try? modelContext.fetch(FetchDescriptor<CalendarEvent>()))?.max { $0.createdAt < $1.createdAt }
                .map { (ChatSubject(kind: .event, id: $0.id, title: $0.title), now()) }
        case .createTask:
            lastCreated = (try? modelContext.fetch(FetchDescriptor<DONNATask>()))?.max { $0.createdAt < $1.createdAt }
                .map { (ChatSubject(kind: .task, id: $0.id, title: $0.title), now()) }
        case .updateEvent(let id, _) where id == lastCreated?.subject.id: lastCreated?.at = now()
        case .updateTask(let id, _) where id == lastCreated?.subject.id:  lastCreated?.at = now()
        default: lastCreated = nil
        }
    }

    private func placeProposal(_ text: String) -> (text: String, json: String)? {
        PlaceTalk.proposal(in: text, subject: AppRouter.shared.subject, last: correctable?.subject, modelContext: modelContext, now: now())
    }

    private var correctable: EntryTalk.Entry? {
        guard let last = lastCreated, now().timeIntervalSince(last.at) < Self.correctionWindow else { return nil }
        return EntryTalk.entry(for: last.subject, modelContext: modelContext)
    }

    /// True if the message corrected the entry made just before and has been answered.
    private func handleCorrection(_ text: String) async -> Bool {
        guard AppRouter.shared.subject == nil, let entry = correctable, Correction.concerns(text, title: entry.subject.title) else { return false }
        var change = Correction.change(in: text, for: entry, now: now())
        if change == nil, Correction.isObjection(text) { change = try? await EntryTalk.askModel(text, for: entry) }
        if Swift.Task.isCancelled {
            lastAssistantMessage = "Abgebrochen."
            phase = .idle
            return true
        }
        guard let change, let proposal = EntryTalk.proposal(change, for: entry.subject, modelContext: modelContext, now: now()) else { return false }
        offer(proposal.text, proposal.json)
        return true
    }

    /// A model's „new" appointment that is really the one from just before.
    func correction(of json: String, for text: String) -> (text: String, json: String)? {
        guard var data = Self.object(json), data["type"] as? String == "createEvent", ["none", nil].contains(data["recurrence"] as? String),
              let entry = correctable, entry.subject.kind == .event else { return nil }
        let sameTitle = (data["title"] as? String)?.lowercased() == entry.subject.title.lowercased()
        guard sameTitle || data["correctsLast"] as? Bool == true else { return nil }
        // Only what the sentence says changes; the model fills in the rest by guessing.
        if let start = entry.start, let minutes = entry.minutes, data["isAllDay"] as? Bool != true {
            let cal = Calendar.current
            func said(_ hour: Any?) -> Bool { Correction.names(hour: hour as? Int, in: text) }
            func put(_ date: Date, _ hour: String, _ minute: String) {
                data[hour] = cal.component(.hour, from: date)
                data[minute] = cal.component(.minute, from: date)
            }
            if DayWords.hits(in: text, now: now()).isEmpty { data["date"] = DateFormatter.isoDate.string(from: start) }
            if !said(data["startHour"]) { put(start, "startHour", "startMinute") }
            if !said(data["endHour"]), let hour = data["startHour"] as? Int,
               let moved = cal.date(bySettingHour: hour, minute: data["startMinute"] as? Int ?? 0, second: 0, of: start) {
                put(moved.addingTimeInterval(TimeInterval((RoutineTalk.length(in: text) ?? minutes) * 60)), "endHour", "endMinute")
            }
        }
        data["type"] = "updateEvent"
        data["eventID"] = entry.subject.id.uuidString
        guard let out = (try? JSONSerialization.data(withJSONObject: data, options: [.sortedKeys])).map({ String(decoding: $0, as: UTF8.self) }),
              let summary = ProposalDraft(json: out, now: now())?.summary else { return nil }
        return ("Den Termin von eben ändern: " + summary, out)
    }

    /// The day the sentence names beats the one the model worked out.
    private func withRightDay(_ json: String, for text: String) -> String {
        guard var data = Self.object(json), let type = data["type"] as? String,
              let key = ["createEvent": "date", "createTask": "dueDate", "skipRoutine": "date"][type],
              data["endDate"] == nil, ["none", nil].contains(data["recurrence"] as? String), data["isAnnual"] as? Bool != true,
              let proposed = (data[key] as? String).flatMap({ DateFormatter.isoDate.date(from: $0) }),
              let right = DayWords.corrected(proposed, for: text, now: now()) else { return json }
        data[key] = DateFormatter.isoDate.string(from: right)
        return (try? JSONSerialization.data(withJSONObject: data, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? json
    }

    // MARK: - Existing entries

    /// True if the message was about an existing entry and has been answered.
    private func handleEntryTalk(_ text: String) async -> Bool {
        let chosen = AppRouter.shared.subject
        let entry: EntryTalk.Entry
        if let chosen {
            guard let found = EntryTalk.entry(for: chosen, modelContext: modelContext) else {
                AppRouter.shared.subject = nil
                return false
            }
            entry = found
        } else {
            switch EntryTalk.find(in: text, modelContext: modelContext, now: now()) {
            case nil:
                return false
            case .one(let found):
                entry = found
            case .several(let list):
                guard let card = EntryTalk.deleteAll(list) else { return false }
                offer(card.text, card.json)
                return true
            case .ask(let question, let options):
                askWhich(question, options: options, for: text)
                return true
            }
        }
        return await answerEntry(text, entry: entry, chosen: chosen != nil)
    }

    private func askWhich(_ question: String, options: [EntryTalk.Entry], for text: String) {
        pendingEntryChoice = (text, options)
        currentClarification = question
        quickReplies = options.map { EntryTalk.label($0) }
        lastReplyIsLocalOnly = true
        phase = .clarifying
    }

    /// „kino doch nicht" while the last change was something else: that entry, or nothing.
    private func takeBack(named: [String], text: String) {
        let phrase = named.joined(separator: " ")
        switch EntryTalk.find(in: phrase + " löschen", modelContext: modelContext, now: now()) {
        case .one(let entry)?:
            if let card = EntryTalk.proposal(EntryChange(action: .delete), for: entry.subject, modelContext: modelContext, now: now()) {
                return offer(card.text, card.json)
            }
        case .several(let list)?:
            return askWhich("Welchen Eintrag meinst du?", options: list, for: phrase + " löschen")
        case .ask(let question, let options)?:
            return askWhich(question, options: options, for: phrase + " löschen")
        case nil:
            break
        }
        let name = phrase.prefix(1).uppercased() + phrase.dropFirst()
        lastAssistantMessage = "„\(name)“ finde ich nicht im Plan. Ich nehme nichts anderes zurück, alles bleibt, wie es ist."
        lastReplyIsLocalOnly = true
        phase = .idle
    }

    /// The change a sentence asks for, on the entry it is about.
    private func answerEntry(_ text: String, entry: EntryTalk.Entry, chosen: Bool) async -> Bool {

        var change = EntryTalk.change(in: text, for: entry, now: now())
        if change == nil { change = try? await EntryTalk.askModel(text, for: entry) }
        if Swift.Task.isCancelled {
            lastAssistantMessage = "Abgebrochen."
            phase = .idle
            return true
        }
        if let change, let proposal = EntryTalk.proposal(change, for: entry.subject, modelContext: modelContext, now: now()) {
            currentProposal = proposal.text
            pendingProposalJSON = proposal.json
            lastReplyIsLocalOnly = true
            phase = .awaitingConsent
            return true
        }
        if let change, let said = EntryTalk.nothingToday(change, for: entry.subject, modelContext: modelContext, now: now()) {
            lastAssistantMessage = said
            lastReplyIsLocalOnly = true
            phase = .idle
            return true
        }
        // Only named in passing: let the normal chat have a go.
        guard chosen else { return false }
        currentClarification = EntryTalk.help(for: entry.subject.title)
        lastReplyIsLocalOnly = true
        phase = .clarifying
        return true
    }

    // MARK: - Weekly check-in

    /// Check-in answers and crisis messages are never part of Gemini's history.
    func staysLocal(_ text: String) -> Bool {
        if CrisisSupport.detect(text) || (checkIn != nil && !WeeklyCheckIn.isUnrelated(text)) { return true }
        if ReturnFlow.warm(text) != nil || returnPick != nil { return true }
        // Medicine and questions about DONNA herself never reach Gemini, not even as history.
        if AppHelpAnswers.detect(text) != nil { return true }
        if (routineSetup != nil && !RoutineSetup.isUnrelated(text)) || RoutineSetup.isStart(text) || RoutineSetup.wish(in: text) != nil { return true }
        if RoutineTalk.change(in: text, modelContext: modelContext, now: now()) != nil || RoutineTalk.once(in: text, modelContext: modelContext, now: now()) != nil { return true }
        if placeProposal(text) != nil { return true }
        if let entry = correctable, Correction.concerns(text, title: entry.subject.title), Correction.change(in: text, for: entry, now: now()) != nil { return true }
        if AppRouter.shared.subject != nil || MemoryNote.fact(in: text) != nil || MemoryNote.isQuestion(text) || UndoTalk.isTakeBack(text) || MissedAnswer.isQuestion(text) { return true }
        if pendingSwap != nil || pendingTaskWeek != nil || SwapTalk.read(text, modelContext: modelContext, now: now()) != nil || TaskTalk.read(text, now: now()) != nil { return true }
        if SimpleEntry.read(text, now: now()) != nil || SleepTalk.proposal(in: text, modelContext: modelContext) != nil { return true }
        if let plain = Politeness.unwrapped(text), SimpleEntry.read(plain, now: now()) != nil { return true }
        if ReminderTalk.read(text, now: now()) != nil || Politeness.unwrapped(text).flatMap({ ReminderTalk.read($0, now: now()) }) != nil { return true }
        guard let entry = EntryTalk.mentionedEntry(in: text, modelContext: modelContext, now: now()) else { return false }
        return EntryTalk.change(in: text, for: entry, now: now()) != nil
    }

    private func apply(_ incoming: WeeklyCheckIn.Reply) {
        var reply = incoming
        if !reply.notesToSave.isEmpty,
           case .success = handler().execute(.rememberNotes(reply.notesToSave)) {
        } else if !reply.notesToSave.isEmpty {
            reply.text = "Das konnte ich gerade nicht speichern. Deine Änderungen an den Routinen bleiben bestehen."
        }
        checkIn = reply.state
        quickReplies = reply.proposalJSON == nil ? reply.quickReplies : []
        lastReplyIsLocalOnly = true
        if let json = reply.proposalJSON {
            currentProposal = reply.text
            pendingProposalJSON = json
            phase = .awaitingConsent
        } else if reply.state != nil {
            currentClarification = reply.text
            phase = .clarifying
        } else {
            lastAssistantMessage = reply.text
            phase = .idle
        }
    }

    private func apply(_ reply: RoutineSetup.Reply) {
        routineSetup = reply.state
        quickReplies = reply.proposalJSON == nil ? reply.quickReplies : []
        lastReplyIsLocalOnly = true
        if let json = reply.proposalJSON {
            let change = routineChange(for: json)
            replacedProposalJSON = change == nil ? nil : json
            offer(change?.text ?? reply.text, change?.json ?? json)
        } else if reply.state != nil {
            currentClarification = reply.text
            phase = .clarifying
        } else {
            lastAssistantMessage = reply.text
            phase = .idle
        }
    }

    private func continueSetup(_ text: String, state: RoutineSetupState) async {
        var next = RoutineSetup.answer(text, state: state, now: now())
        if next == nil, let wish = state.queue.first {
            next = (try? await ModelChoice.entryChange.answerObject(RoutineSetup.request(text, step: RoutineSetup.step(wish)))).flatMap { RoutineSetup.merge($0, into: state) }
        }
        if Swift.Task.isCancelled {
            quickReplies = state.queue.first.map(RoutineSetup.quickReplies) ?? []
            lastAssistantMessage = "Abgebrochen."
            phase = .idle
            return
        }
        if let next { return apply(RoutineSetup.ask(next, modelContext: modelContext, prefix: RoutineSetup.noted(before: state.queue.first, after: next.queue.first))) }
        var again = state
        again.misses += 1
        apply(RoutineSetup.ask(again, modelContext: modelContext, prefix: "Das habe ich nicht verstanden. "))
    }

    /// The proposal card was answered: go on with the next routine or close the check-in.
    private func continueCheckIn(accepted: Bool) {
        if let setup = routineSetup {
            clearTransientState()
            let reply = RoutineSetup.afterProposal(accepted: accepted, state: setup, modelContext: modelContext)
            _ = handler().execute(.postAssistantMessage(
                content: reply.text, outputType: reply.state == nil ? .interpretation : .clarification, isLocalOnly: true))
            return apply(reply)
        }
        guard let state = checkIn else { return }
        clearTransientState()
        let reply = WeeklyCheckIn.afterProposal(accepted: accepted, state: state, modelContext: modelContext, now: now())
        _ = handler().execute(.postAssistantMessage(
            content: reply.text,
            outputType: reply.state == nil ? .interpretation : .clarification,
            isLocalOnly: true
        ))
        apply(reply)
    }

    private func persistSystemMessage(_ text: String, isPrivate: Bool = false) {
        let result = handler()
            .execute(.postAssistantMessage(content: text, outputType: .interpretation, isLocalOnly: isPrivate || isInDialog || isAboutExistingEntry))
        if case .failure(let error) = result {
            // The chat can't carry the message — surface it through the error banner instead.
            lastError = error.localizedDescription
        }
    }

    static let rejected = "Abgelehnt. Es bleibt alles, wie es war."

    func reject() {
        AppRouter.shared.subject = nil
        // Said out loud: the proposal stays readable above and would look accepted.
        if !isInDialog { persistSystemMessage(Self.rejected) }
        clearTransientState()
        phase = .idle
        continueCheckIn(accepted: false)
    }

    // MARK: - Proposal editing (V2-S4)

    /// Editable draft of the pending proposal, or nil if this proposal type has nothing
    /// the user can adjust (e.g. skipping a routine).
    func makeProposalDraft() -> ProposalDraft? {
        guard phase == .awaitingConsent, let json = pendingProposalJSON else { return nil }
        return ProposalDraft(json: json, now: now())
    }

    /// Replaces the pending proposal with the user's edit. Nothing is executed — the user
    /// still confirms the adjusted proposal explicitly.
    func applyProposalEdit(_ draft: ProposalDraft) {
        guard phase == .awaitingConsent, let json = draft.json() else { return }
        pendingProposalJSON = json
        currentProposal = draft.summary
        isEditingProposal = false
        proposalNote = nil
        persistSystemMessage("Angepasst: \(draft.summary)", isPrivate: !draft.place.isEmpty)
    }

    // MARK: - The other reading of a proposal

    private func show(_ reading: SwapTalk.Reading) {
        switch reading {
        case .card(let text, let json):
            offer(text, json)
        case .ask(let question, let options, let pending):
            pendingSwap = pending
            currentClarification = question
            quickReplies = options
            lastReplyIsLocalOnly = true
            phase = .clarifying
        case .say(let text):
            lastAssistantMessage = text
            lastReplyIsLocalOnly = true
            phase = .idle
        }
    }

    private func finishReturn(kept: [UUID]) {
        let done = ReturnFlow.finish(kept: kept, modelContext: modelContext)
        if let json = done.json { return offer(done.text, json) }
        lastAssistantMessage = done.text
        lastReplyIsLocalOnly = true
        phase = .idle
    }

    private func offer(_ text: String, _ json: String) {
        currentProposal = text
        pendingProposalJSON = json
        lastReplyIsLocalOnly = true
        phase = .awaitingConsent
    }

    // MARK: - Several entries on one card (R1-10)

    /// One entry is an ordinary card; several (or anything not understood) are one card with lines.
    private func offer(items: [String], unread: [String]) {
        if items.count == 1, unread.isEmpty, let draft = ProposalDraft(json: items[0], now: now()) {
            return offer(draft.summary, items[0])
        }
        offer(SimpleEntry.heading(count: items.count), SimpleEntry.batchJSON(items: items, unread: unread))
    }

    struct BatchLine: Identifiable {
        let id: Int
        let text: String
        let warning: String?
        /// Removing or skipping an existing entry has nothing to change.
        let canChange: Bool
    }

    /// The lines of an open card with several entries, each with its own overlap.
    var batchLines: [BatchLine] {
        guard phase == .awaitingConsent, let batch = SimpleEntry.batch(in: pendingProposalJSON) else { return [] }
        return batch.items.enumerated().map { i, json in
            let draft = ProposalDraft(json: json, now: now())
            let said = Self.object(json)?["lineText"] as? String
            return BatchLine(id: i, text: said ?? draft?.summary ?? "Eintrag", warning: draft.flatMap { overlap(of: $0).overlapWarning }, canChange: draft != nil)
        }
    }

    /// What DONNA did not understand in the message; named on the card, never dropped.
    var batchUnread: [String] {
        guard phase == .awaitingConsent else { return [] }
        return SimpleEntry.batch(in: pendingProposalJSON)?.unread ?? []
    }

    func batchDraft(_ line: Int) -> ProposalDraft? {
        guard let batch = SimpleEntry.batch(in: pendingProposalJSON), batch.items.indices.contains(line) else { return nil }
        return ProposalDraft(json: batch.items[line], now: now())
    }

    /// Changes one line; the user still confirms the whole card.
    func applyBatchEdit(_ line: Int, _ draft: ProposalDraft) {
        guard phase == .awaitingConsent, var batch = SimpleEntry.batch(in: pendingProposalJSON),
              batch.items.indices.contains(line), let json = draft.json() else { return }
        batch.items[line] = json
        pendingProposalJSON = SimpleEntry.batchJSON(items: batch.items, unread: batch.unread)
        persistSystemMessage("Angepasst: \(draft.summary)", isPrivate: true)
    }

    /// Takes one line off the card. The last line left becomes an ordinary card.
    func removeBatchLine(_ line: Int) {
        guard phase == .awaitingConsent, var batch = SimpleEntry.batch(in: pendingProposalJSON), batch.items.indices.contains(line) else { return }
        batch.items.remove(at: line)
        if batch.items.isEmpty { return reject() }
        offer(items: batch.items, unread: batch.unread)
    }

    /// Drops the note about what was not understood.
    func dismissBatchUnread() {
        guard phase == .awaitingConsent, let batch = SimpleEntry.batch(in: pendingProposalJSON) else { return }
        offer(items: batch.items, unread: [])
    }

    private static func object(_ json: String?) -> [String: Any]? {
        json.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    /// A „new" routine with the name of an existing one is a change of that one.
    private func routineChange(for json: String) -> (text: String, json: String)? {
        guard let data = Self.object(json), data["type"] as? String == "createRoutine", let title = (data["title"] as? String)?.lowercased(),
              let same = activeRoutines.first(where: { $0.title.lowercased() == title }) else { return nil }
        var wish = wish(of: data)
        // „Today" is only the default of a new routine; an existing one may have had its turn already.
        if let start = wish.startDate, Calendar.current.isDate(start, inSameDayAs: now()) { wish.startDate = nil }
        return RoutineTalk.proposal(wish, for: same, modelContext: modelContext, now: now())
    }

    private var activeRoutines: [Routine] {
        ((try? modelContext.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []).filter(\.isActive)
    }

    /// The rhythm and time a proposal carries.
    private func wish(of data: [String: Any]) -> RoutineWish {
        var wish = RoutineSetup.wish(from: data)
        if let n = data["intervalDays"] as? Int, n > 1 { wish.intervalDays = n; return wish }
        switch (data["frequency"] as? String).flatMap(RoutineFrequency.init(rawValue:)) {
        case .daily:    wish.weekdays = Array(1...7)
        case .weekdays: wish.weekdays = Array(2...6)
        case .weekly:   wish.timesPerWeek = 1
        case .custom:
            let days = (data["weekdays"] as? [Int] ?? []).filter { (1...7).contains($0) }.map { $0 % 7 + 1 }
            if !days.isEmpty { wish.weekdays = days }
        case nil: break
        }
        return wish
    }

    /// What else the proposal could mean; one more button on the card.
    var alternative: (label: String, json: String)? {
        guard phase == .awaitingConsent, let data = Self.object(pendingProposalJSON) else { return nil }
        if let replaced = replacedProposalJSON { return ("Lieber zusätzlich", replaced) }
        switch data["type"] as? String {
        case "createRoutine":
            let title = data["title"] as? String ?? ""
            let category = RoutineSetup.wish(from: data).category
            guard let similar = activeRoutines.first(where: { Activities.covers($0, title: title, category: category) }),
                  let change = RoutineTalk.proposal(wish(of: data), for: similar, modelContext: modelContext, now: now()) else { return nil }
            return ("Stattdessen „\(similar.title)“ ändern", change.json)
        case "createEvent":
            guard data["isAllDay"] as? Bool != true, data["isAnnual"] as? Bool != true, ["none", nil].contains(data["recurrence"] as? String),
                  let draft = makeProposalDraft() else { return nil }
            let words = DayAdvisor.category(of: draft.title)
            let category = words == .custom ? (data["category"] as? String).flatMap(RoutineCategory.init(rawValue:)) ?? .custom : words
            let times = draft.normalizedEventTimes
            guard let occ = Activities.occurrence(title: draft.title, category: category, on: times.start, modelContext: modelContext),
                  let routine = occ.routine,
                  let json = try? JSONSerialization.data(withJSONObject: Activities.json(
                    occurrence: occ, title: draft.title, start: times.start, minutes: Int(times.end.timeIntervalSince(times.start) / 60)), options: [.sortedKeys]) else { return nil }
            return ("Zählt als „\(routine.title)“", String(decoding: json, as: UTF8.self))
        case "moveOccurrence":
            // A second block on a day that has one: skipping today is the other way.
            guard data["extraBlock"] as? Bool == true, let id = data["occurrenceID"] as? String,
                  let json = try? JSONSerialization.data(withJSONObject: ["type": "skipOccurrence", "occurrenceID": id], options: [.sortedKeys]) else { return nil }
            return ("Heute einfach auslassen", String(decoding: json, as: UTF8.self))
        default: return nil
        }
    }

    func useAlternative() {
        guard let other = alternative, let data = Self.object(other.json) else { return }
        replacedProposalJSON = nil
        pendingProposalJSON = other.json
        proposalNote = nil
        if ["countAsRoutine", "skipOccurrence"].contains(data["type"] as? String) {
            // The button says exactly what happens, so it is the confirmation.
            return confirm()
        }
        currentProposal = ProposalDraft(json: other.json, now: now())?.summary ?? currentProposal
        persistSystemMessage("Angepasst: \(currentProposal ?? "")")
    }

    // MARK: - Overlaps on the card (V2-S6b)

    /// Titles of existing entries must not reach Gemini's history.
    private var isAboutExistingEntry: Bool { pendingProposalJSON?.contains("ID\"") == true }

    private func overlap(of draft: ProposalDraft) -> ConflictResult {
        guard draft.kind == .event, !draft.isWholeDay, let json = draft.json(), let command = buildCommand(from: json) else { return .none }
        let own: UUID?
        switch command {
        case .createEvent:           own = nil
        case .updateEvent(let id, _): own = id
        default:                     return .none
        }
        let events = ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events
        let times = draft.normalizedEventTimes
        return ConflictDetector().checkTimedEvent(start: times.start, end: times.end, against: events, sleepWindows: [], excludingEventId: own)
    }

    /// Said before the user confirms, not afterwards.
    var proposalWarning: String? {
        if let span = moveSpan() { return Self.moveWarning(busy(during: span)) }
        if let warning = routineTimeWarning() { return warning }
        return makeProposalDraft().flatMap { overlap(of: $0).overlapWarning }
    }

    // MARK: - Overlaps when moving (R1-05)

    /// Something with a time that a moved entry would sit on.
    private struct Busy { let title: String; let start: Date; let end: Date; let sameRoutine: Bool }
    private struct MoveSpan { var start: Date; var end: Date; let event: UUID?; let occurrence: RoutineOccurrence? }

    /// The new time of an existing entry the card moves (an appointment or one routine entry).
    private func moveSpan(_ json: String? = nil) -> MoveSpan? {
        let json = json ?? pendingProposalJSON
        guard phase == .awaitingConsent, let json, let data = Self.object(json) else { return nil }
        let cal = Calendar.current
        switch data["type"] as? String {
        case "moveOccurrence":
            guard let id = (data["occurrenceID"] as? String).flatMap(UUID.init(uuidString:)),
                  let occ = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).first(where: { $0.id == id }),
                  let base = (data["date"] as? String).flatMap({ DateFormatter.isoDate.date(from: $0) }),
                  let start = cal.date(bySettingHour: data["startHour"] as? Int ?? 9, minute: data["startMinute"] as? Int ?? 0, second: 0, of: base) else { return nil }
            return MoveSpan(start: start, end: start.addingTimeInterval(TimeInterval(max(occ.minutes, 5) * 60)), event: nil, occurrence: occ)
        case "updateEvent":
            guard data["isAllDay"] as? Bool != true, data["isAnnual"] as? Bool != true,
                  let id = (data["eventID"] as? String).flatMap(UUID.init(uuidString:)), let draft = ProposalDraft(json: json, now: now()) else { return nil }
            let times = draft.normalizedEventTimes
            return MoveSpan(start: times.start, end: times.end, event: id, occurrence: nil)
        default:
            return nil
        }
    }

    /// Timed appointments and timed routine entries in the span, without the moved entry itself.
    private func busy(during span: MoveSpan) -> [Busy] {
        let events = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events)
            .filter { !$0.isAnnual && !$0.spansWholeDay && $0.id != span.event && $0.startTime < span.end && span.start < $0.endTime }
            .map { Busy(title: $0.title, start: $0.startTime, end: $0.endTime, sameRoutine: false) }
        let routine = span.occurrence?.routine?.id
        let entries = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { $0.status == .scheduled && $0.id != span.occurrence?.id && NotificationPlanner.hasTime($0) }
            .map { Busy(title: $0.title, start: $0.scheduledDate, end: $0.scheduledDate.addingTimeInterval(TimeInterval(max($0.minutes, 5) * 60)),
                        sameRoutine: routine != nil && $0.routine?.id == routine) }
            .filter { $0.start < span.end && span.start < $0.end }
        return (events + entries).sorted { $0.start < $1.start }
    }

    /// A routine that gets a new time for good: its entries of the next two weeks at that time,
    /// checked like a move. Named once, with the first day it happens.
    private func routineTimeWarning() -> String? {
        guard phase == .awaitingConsent, let data = Self.object(pendingProposalJSON), data["type"] as? String == "updateRoutine",
              let hour = data["preferredTimeHour"] as? Int, data["isFlexible"] as? Bool != true,
              let id = (data["routineID"] as? String).flatMap(UUID.init(uuidString:)),
              let routine = ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []).first(where: { $0.id == id }) else { return nil }
        let cal = Calendar.current
        let minutes = max(data["durationMinutes"] as? Int ?? routine.durationMinutes, 5)
        let now = now()
        guard let horizon = cal.date(byAdding: .day, value: 14, to: now) else { return nil }
        let days = routine.occurrences
            .filter { $0.status == .scheduled && $0.scheduledDate < horizon && cal.startOfDay(for: $0.scheduledDate) >= cal.startOfDay(for: now) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
        var hit: (day: Date, busy: [Busy])?
        var count = 0
        for occ in days {
            guard let start = cal.date(bySettingHour: hour, minute: data["preferredTimeMinute"] as? Int ?? 0, second: 0, of: occ.scheduledDate),
                  start > now else { continue }
            let busy = busy(during: MoveSpan(start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60)), event: nil, occurrence: occ))
                .filter { !$0.sameRoutine }
            guard !busy.isEmpty else { continue }
            count += 1
            if hit == nil { hit = (start, busy) }
        }
        guard let hit, let first = hit.busy.first else { return nil }
        let more = count > 1 ? " Das passiert in den nächsten zwei Wochen an \(count) Tagen." : ""
        return "Am \(DayWords.label(hit.day)) überschneidet sich das mit „\(first.title)“ (\(FlexibleTime.clock(first.start))–\(FlexibleTime.clock(first.end))).\(more)"
    }

    private static func moveWarning(_ busy: [Busy]) -> String? {
        guard let first = busy.first else { return nil }
        let others = busy.count - 1
        let suffix = others == 0 ? "" : others == 1 ? " Dazu kommt noch ein weiterer Eintrag." : " Dazu kommen noch \(others) weitere Einträge."
        if first.sameRoutine { return "An dem Tag steht „\(first.title)“ schon um \(FlexibleTime.clock(first.start)) Uhr.\(suffix)" }
        return "Überschneidet sich mit „\(first.title)“ (\(FlexibleTime.clock(first.start))–\(FlexibleTime.clock(first.end))).\(suffix)"
    }

    /// The next free start on the same day, for „Lieber um …" on the card. nil if nothing is in the way or no time is left.
    var freeStart: Date? {
        guard proposalWarning != nil else { return nil }
        guard var span = moveSpan() else { return freeAlternative?.start }
        let cal = Calendar.current
        let day = span.start, length = span.end.timeIntervalSince(span.start)
        for _ in 0..<8 {
            guard let until = busy(during: span).map(\.end).max() else { break }
            span.start = until
            span.end = until.addingTimeInterval(length)
        }
        guard busy(during: span).isEmpty, cal.isDate(span.start, inSameDayAs: day), span.start > now(),
              let latest = cal.date(bySettingHour: 22, minute: 0, second: 0, of: day), span.end <= latest else { return nil }
        return span.start
    }

    /// „Lieber um …": the card moves to the free time; the user still confirms.
    func useFreeStart() {
        guard let start = freeStart else { return }
        guard let span = moveSpan(), var data = Self.object(pendingProposalJSON) else {
            if let free = freeAlternative { applyProposalEdit(free) }
            return
        }
        let cal = Calendar.current
        if span.occurrence == nil, var draft = makeProposalDraft() {
            draft.start = start
            draft.end = start.addingTimeInterval(span.end.timeIntervalSince(span.start))
            return applyProposalEdit(draft)
        }
        data["date"] = DateFormatter.isoDate.string(from: start)
        data["startHour"] = cal.component(.hour, from: start)
        data["startMinute"] = cal.component(.minute, from: start)
        guard let out = (try? JSONSerialization.data(withJSONObject: data, options: [.sortedKeys])).map({ String(decoding: $0, as: UTF8.self) }) else { return }
        pendingProposalJSON = out
        currentProposal = "„\(span.occurrence?.title ?? "Routine")“ nur diesmal auf \(DayWords.label(start)), \(FlexibleTime.clock(start)) Uhr legen?"
        proposalNote = nil
        persistSystemMessage("Angepasst: \(currentProposal ?? "")", isPrivate: true)
    }

    /// The same proposal right after whatever is in the way, if that is still a reasonable time.
    var freeAlternative: ProposalDraft? {
        guard var draft = makeProposalDraft() else { return nil }
        let cal = Calendar.current
        let day = draft.date
        for _ in 0..<6 {
            guard let busyUntil = overlap(of: draft).overlappingEvents.map(\.endTime).max() else { break }
            let length = draft.normalizedEventTimes.end.timeIntervalSince(draft.normalizedEventTimes.start)
            draft.start = busyUntil
            draft.end = busyUntil.addingTimeInterval(length)
        }
        guard !overlap(of: draft).hasConflicts, cal.isDate(draft.start, inSameDayAs: day), draft.start > now(),
              let latest = cal.date(bySettingHour: 22, minute: 0, second: 0, of: day), draft.end <= latest else { return nil }
        return draft
    }

    // MARK: - Answering a proposal in writing

    /// „ja", „lieber 30 Minuten später", „nein". Changes only the card; the user still confirms.
    func answerProposal(_ text: String) async {
        guard phase == .awaitingConsent else { return }
        _ = handler().execute(.postUserMessage(content: text, isLocalOnly: isInDialog || isAboutExistingEntry))
        wasRevised = true
        proposalNote = nil
        // „mach das rückgängig" with a card open: nothing has happened yet, so the card goes.
        if UndoTalk.isTakeBack(text) { return reject() }
        if let bad = DayWords.impossibleDate(in: text, now: now()) {
            proposalNote = "Den \(bad) gibt es nicht. Die Karte ist unverändert."
            return
        }
        let draft = makeProposalDraft()
        // A routine for one day („Lernen nur am Freitag") or one entry moved: their own way.
        if draft == nil, let reading = routineCardChange(text) {
            if let card = reading { return replaceCard(card.text, card.json) }
            proposalNote = notUnderstood(text, title: "")
            return
        }
        var changed = draft
        var understood = false
        switch ProposalTalk.read(text, title: draft?.title ?? "", start: draft?.moment, now: now()) {
        case .yes: return confirm()
        case .no:  return reject()
        case .change(let change):  understood = changed?.apply(change) ?? false
        case .longer(let minutes): understood = changed?.lengthen(by: minutes) ?? false
        case .somethingElse: break
        case .askModel:
            guard let draft, let kind: ChatSubject.Kind = [.event: .event, .task: .task, .routine: .routine, .routineUpdate: .routine][draft.kind] else { break }
            let times = draft.normalizedEventTimes
            let request = EntryChange.request(
                text: EntryTalk.withoutTitle(text, draft.title), kind: kind, start: draft.moment,
                durationMinutes: draft.kind == .event && !draft.isWholeDay ? Int(times.end.timeIntervalSince(times.start) / 60) : nil)
            let change = (try? await ModelChoice.entryChange.answerObject(request)).flatMap(EntryChange.init(answer:))
            guard phase == .awaitingConsent else { return }
            if change?.action == .delete { return reject() }
            understood = change.map { changed?.apply($0) ?? false } ?? false
        }
        if understood, let changed {
            applyProposalEdit(changed)
        } else {
            proposalNote = batchLines.isEmpty
                ? notUnderstood(text, title: draft?.title ?? "")
                : "Das habe ich nicht verstanden. Die Einträge sind unverändert. Bestätige sie, lehne sie ab oder ändere einzelne Zeilen auf der Karte."
        }
    }

    /// What was not understood, and that nothing changed (R2-04).
    private func notUnderstood(_ text: String, title: String) -> String {
        // Thanks, a question or a new request is no answer to the card: no words picked out of it.
        if Self.isOtherThanAnAnswer(text) {
            return "Dieser Vorschlag ist noch offen. Bestätige ihn, lehne ihn ab oder schreib zum Beispiel „lieber 30 Minuten später“."
        }
        let unknown = ProposalTalk.unknownWords(text, title: title)
        let what = unknown.isEmpty ? "„\(text.trimmingCharacters(in: .whitespacesAndNewlines))“" : unknown.prefix(3).map { "„\($0)“" }.joined(separator: ", ")
        return "\(what) verstehe ich hier nicht. Die Karte ist unverändert. Bestätige sie, lehne sie ab oder schreib zum Beispiel „lieber 30 Minuten später“."
    }

    /// „ok danke", „was hab ich morgen", „ich muss noch das buch bestellen": not meant for the open card.
    static func isOtherThanAnAnswer(_ text: String) -> Bool {
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let words = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let courtesy: Set<String> = ["ok", "okay", "danke", "dankeschön", "super", "gut", "alles", "klar", "prima", "toll", "cool", "vielen", "dank"]
        if !words.isEmpty, words.allSatisfy(courtesy.contains) { return true }
        if text.contains("?") || OverviewAnswers.isQuestion(t) { return true }
        if let first = words.first, ["was", "wann", "wie", "wo", "warum", "welche", "welcher", "hab", "habe", "kannst"].contains(first) { return true }
        if t.firstMatch(of: /^(aufgabe|termin|ich muss|ich will|ich möchte|erinner|trag|neue?r?)\b/) != nil { return true }
        let changeSignal = t.firstMatch(of: /\d|\b(doch|lieber|falsch|gesagt|meinte|gemeint|eigentlich|später|früher|statt|sondern|nicht|erst|schon)\b/) != nil
            || !DayWords.hits(in: t).isEmpty
        return words.count >= 4 && !changeSignal
    }

    /// Changes a card for a routine on one day or one moved entry. nil = not such a card;
    /// .some(nil) = such a card, but the answer names no new day or time.
    private func routineCardChange(_ text: String) -> (text: String, json: String)?? {
        guard let json = pendingProposalJSON, var data = Self.object(json), let type = data["type"] as? String,
              ["planRoutineOnce", "moveOccurrence"].contains(type) else { return nil }
        let cal = Calendar.current
        let start: Date
        var minutes = data["durationMinutes"] as? Int ?? 60
        if type == "planRoutineOnce", let t = data["start"] as? Double { start = Date(timeIntervalSince1970: t) }
        else if let base = (data["date"] as? String).flatMap({ DateFormatter.isoDate.date(from: $0) }),
                let s = cal.date(bySettingHour: data["startHour"] as? Int ?? 9, minute: data["startMinute"] as? Int ?? 0, second: 0, of: base) { start = s }
        else { return .some(nil) }
        guard case .change(let change) = ProposalTalk.read(text, title: data["title"] as? String ?? "", start: start, now: now()),
              change.action == .move else { return .some(nil) }
        let hour = change.hour ?? cal.component(.hour, from: start)
        let minute = change.hour != nil ? change.minute ?? 0 : cal.component(.minute, from: start)
        guard var new = cal.date(bySettingHour: hour, minute: minute, second: 0, of: change.day ?? start) else { return .some(nil) }
        if let shift = change.shiftMinutes { new = start.addingTimeInterval(TimeInterval(shift * 60)) }
        if let length = change.durationMinutes { minutes = length }
        if type == "planRoutineOnce" {
            guard let id = (data["routineID"] as? String).flatMap(UUID.init(uuidString:)),
                  let routine = ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []).first(where: { $0.id == id }) else { return .some(nil) }
            let once = RoutineTalk.once(routine, title: data["title"] as? String ?? routine.title, day: cal.startOfDay(for: new),
                                        hour: cal.component(.hour, from: new), minute: cal.component(.minute, from: new), minutes: minutes, now: now())
            return .some(once)
        }
        data["date"] = DateFormatter.isoDate.string(from: new)
        data["startHour"] = cal.component(.hour, from: new)
        data["startMinute"] = cal.component(.minute, from: new)
        guard let out = (try? JSONSerialization.data(withJSONObject: data, options: [.sortedKeys])).map({ String(decoding: $0, as: UTF8.self) }) else { return .some(nil) }
        let title = (currentProposal?.firstMatch(of: /„([^“]+)“/)).map { String($0.1) } ?? "Routine"
        return .some(("„\(title)“ nur diesmal auf \(DayWords.label(new)), \(FlexibleTime.clock(new)) Uhr legen?", out))
    }

    private func replaceCard(_ text: String, _ json: String) {
        pendingProposalJSON = json
        currentProposal = text
        isEditingProposal = false
        proposalNote = nil
        persistSystemMessage("Angepasst: \(text)", isPrivate: true)
    }

    // MARK: - Buttons below DONNA's own messages

    static let rejectionsBeforeAsking = 3

    /// Runs the tapped button. Returns text to send as the user's message, if it is one.
    func perform(_ action: HintAction, on message: ChatMessage, defaults: UserDefaults = .standard) -> String? {
        guard let kind = HintPayload(message: message)?.kind else { return nil }
        let handler = handler()
        _ = handler.execute(.resolveHint(id: message.id))
        // A hint from a tab is settled there: nothing about it turns up in the chat.
        let tab = message.tabRaw
        func reply(_ text: String, actions: [HintAction] = []) {
            let actions = actions.isEmpty && tab != nil ? [HintAction(label: "Alles klar", effect: .close)] : actions
            _ = handler.execute(.postAssistantMessage(content: text, outputType: .interpretation, isLocalOnly: true,
                                                      actionsJSON: actions.isEmpty ? nil : HintPayload(kind: kind, actions: actions).json, tab: tab))
        }
        if action.effect != .reject { defaults.removeObject(forKey: kind.rejectionKey) }
        switch action.effect {
        case .command:
            guard let command = buildCommand(from: action.value) else { return nil }
            // First the command, then the reply: the undo hint belongs to the command.
            switch handler.execute(command) {
            // The undo bar already says what happened.
            case .success(nil) where tab != nil: break
            case .success(let warning): reply([action.done ?? "\(action.label): erledigt.", warning].compactMap { $0 }.joined(separator: " "))
            case .blocked(let reason):  reply(reason)
            case .failure:              reply("Das geht nicht mehr, der Eintrag hat sich inzwischen geändert.")
            }
        case .say:
            return action.value
        case .open:
            if let tab = AppTab(rawValue: action.value) { AppRouter.shared.tab = tab }
        case .close:
            break
        case .reject:
            let count = defaults.integer(forKey: kind.rejectionKey) + 1
            defaults.set(count, forKey: kind.rejectionKey)
            if count >= Self.rejectionsBeforeAsking {
                defaults.removeObject(forKey: kind.rejectionKey)
                reply("Hinweise zu \(kind.topic) passen dir gerade oft nicht. Soll ich sie weglassen?", actions: [
                    .command("Weglassen", ["type": "muteHints", "kind": kind.rawValue]),
                    HintAction(label: "Weiter zeigen", effect: .close),
                ])
            }
        }
        return nil
    }

    // MARK: - External research

    func research(query: String) async -> String {
        do {
            return try await researchClient.research(query: query)
        } catch {
            return "Recherche nicht verfügbar: \(error.localizedDescription)"
        }
    }

    // MARK: - Command builder

    private func buildCommand(from jsonStr: String) -> DONNACommand? {
        guard let data = try? JSONSerialization.jsonObject(with: Data(jsonStr.utf8)) as? [String: Any],
              let type = data["type"] as? String else { return nil }
        let cal = Calendar.current
        func id(_ key: String) -> UUID? { (data[key] as? String).flatMap { UUID(uuidString: $0) } }

        switch type {
        case "createEvent":
            let title    = data["title"]    as? String ?? "Termin"
            let dateStr  = data["date"]     as? String ?? ""
            let isAllDay = data["isAllDay"] as? Bool ?? false
            let isLocked = data["isLocked"] as? Bool ?? false
            let isAnnual = data["isAnnual"] as? Bool ?? false
            let notes    = data["notes"]    as? String
            let place    = (data["location"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            guard let base = DateFormatter.isoDate.date(from: dateStr) else { return nil }
            let start: Date
            let end: Date
            if isAllDay || isAnnual {
                start = cal.startOfDay(for: base)
                end   = CalendarEvent.endOfDay(isAnnual ? base : lastDay(data, from: base))
            } else {
                let startHour = data["startHour"]   as? Int ?? 9
                let startMin  = data["startMinute"] as? Int ?? 0
                let endHour   = data["endHour"]     as? Int ?? 10
                let endMin    = data["endMinute"]   as? Int ?? 0
                guard let s = cal.date(bySettingHour: startHour, minute: startMin, second: 0, of: base),
                      let e = cal.date(bySettingHour: endHour,   minute: endMin,   second: 0, of: base)
                else { return nil }
                start = s
                // „22 bis 2 Uhr" ends the next day.
                end   = e <= s ? cal.date(byAdding: .day, value: 1, to: e) ?? e : e
            }
            if !(isAllDay || isAnnual),
               let recurrence = (data["recurrence"] as? String).flatMap(EventRecurrence.init(rawValue:)) {
                return .createEventSeries(title: title, start: start, end: end, locked: isLocked, notes: notes, recurrence: recurrence, allowsSleepHours: data["allowSleepHours"] as? Bool ?? false, location: place)
            }
            let prep = (data["prepMinutes"] as? Int).flatMap { $0 > 0 ? $0 : nil }
            return .createEvent(title: title, start: start, end: end, locked: isLocked, notes: notes, isAnnual: isAnnual, prepMinutes: prep,
                                allowsSleepHours: data["allowSleepHours"] as? Bool ?? false,
                                category: (data["category"] as? String).flatMap(RoutineCategory.init(rawValue:)), location: place)

        case "createTask":
            let title      = data["title"]    as? String ?? "Aufgabe"
            let dueDateStr = data["dueDate"]  as? String
            let dueDate    = dueDateStr.flatMap { DateFormatter.isoDate.date(from: $0) }
            let priority   = Priority(rawValue: data["priority"] as? String ?? "none") ?? .none
            if let window = Self.taskWindow(data["within"] as? String, until: dueDate) {
                return .createTask(title: title, dueDate: window.end, priority: priority, notes: data["notes"] as? String, windowStart: window.start)
            }
            let due = dueTime(data, on: dueDate)
            return .createTask(title: title, dueDate: due.date, priority: priority, notes: data["notes"] as? String, dueTimeIncluded: due.timed)

        case "createRoutine":
            let title     = data["title"]             as? String ?? "Routine"
            let freq      = RoutineFrequency(rawValue: data["frequency"] as? String ?? "daily") ?? .daily
            let duration  = data["durationMinutes"]   as? Int ?? 30
            let category  = RoutineCategory(rawValue: data["category"] as? String ?? "custom") ?? .custom
            let h         = data["preferredTimeHour"]   as? Int
            let m         = data["preferredTimeMinute"] as? Int
            let preferred: Date? = (h != nil && m != nil)
                ? cal.date(bySettingHour: h!, minute: m!, second: 0, of: now())
                : nil
            return .createRoutine(definition: RoutineDefinition(
                title: title, frequency: freq,
                preferredTimeOfDay: preferred, durationMinutes: duration, category: category,
                // The model counts 1 = Monday, Calendar 1 = Sunday.
                weekdays: (data["weekdays"] as? [Int] ?? []).filter { (1...7).contains($0) }.map { $0 % 7 + 1 },
                isFlexible: data["isFlexible"] as? Bool ?? false,
                dayPart: (data["dayPart"] as? String).flatMap(DayPart.init(rawValue:)),
                intervalDays: RoutineKind.resolve(data) == .due ? RoutineKind.interval(data) ?? 7 : data["intervalDays"] as? Int ?? 0,
                startDate: (data["startDate"] as? String).flatMap { DateFormatter.isoDate.date(from: $0) },
                kind: RoutineKind.resolve(data)
            ))

        case "skipRoutine":
            guard let routine = resolveRoutine(named: data["routineTitle"] as? String ?? data["title"] as? String) else { return nil }
            let dateStr = data["date"] as? String
            let day = dateStr.flatMap { DateFormatter.isoDate.date(from: $0) } ?? now()
            let occurrences = (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []
            guard let occ = occurrences.first(where: {
                $0.routine?.id == routine.id
                    && $0.status == .scheduled
                    && cal.isDate($0.scheduledDate, inSameDayAs: day)
            }) else { return nil }
            return .skipOccurrence(id: occ.id, reason: data["reason"] as? String)

        case "updateRoutine":
            let byID = (data["routineID"] as? String).flatMap { UUID(uuidString: $0) }.flatMap { id in
                ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []).first { $0.id == id }
            }
            guard let routine = byID ?? resolveRoutine(named: data["routineTitle"] as? String ?? data["title"] as? String) else { return nil }
            var preferred = routine.preferredTimeOfDay
            if let h = data["preferredTimeHour"] as? Int {
                let m = data["preferredTimeMinute"] as? Int ?? 0
                preferred = cal.date(bySettingHour: h, minute: m, second: 0, of: now()) ?? preferred
            }
            return .updateRoutine(
                id: routine.id,
                title: data["newTitle"] as? String ?? routine.title,
                frequency: (data["frequency"] as? String).flatMap(RoutineFrequency.init(rawValue:)) ?? routine.frequency,
                preferredTimeOfDay: data["isFlexible"] as? Bool == true ? nil : preferred,
                durationMinutes: data["durationMinutes"] as? Int,
                weekdays: (data["weekdays"] as? [Int]).map { $0.filter { (1...7).contains($0) }.map { $0 % 7 + 1 } },
                // Without a word about it, the kind of time stays; a clock time makes it fixed.
                isFlexible: data["isFlexible"] as? Bool ?? (data["preferredTimeHour"] is Int ? false : nil),
                dayPart: (data["dayPart"] as? String).flatMap(DayPart.init(rawValue:)),
                intervalDays: data["intervalDays"] as? Int,
                startDate: (data["startDate"] as? String).flatMap { DateFormatter.isoDate.date(from: $0) },
                kind: (data["kind"] as? String).flatMap(RoutineKind.init(rawValue:))
            )
        case "setPlace":
            guard let place = data["place"] as? String else { return nil }
            if let event = id("eventID") {
                var changes = EventChanges()
                changes.location = .set(place)
                return .updateEvent(id: event, changes: changes)
            }
            guard let id = id("occurrenceID"),
                  let occ = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).first(where: { $0.id == id }) else { return nil }
            return .rescheduleOccurrence(id: id, newDate: occ.scheduledDate, place: .set(place))
        case "planRoutineOnce":
            guard let routine = id("routineID"), let start = data["start"] as? Double else { return nil }
            return .planRoutineOnce(routineID: routine, title: data["title"] as? String ?? "Routine", start: Date(timeIntervalSince1970: start), minutes: data["durationMinutes"] as? Int ?? 60)
        case "countAsRoutine":
            guard let occurrence = id("occurrenceID"), let start = data["start"] as? Double else { return nil }
            return .countAsRoutine(occurrenceID: occurrence, eventID: id("eventID"), title: data["title"] as? String ?? "Routine",
                                   start: Date(timeIntervalSince1970: start), minutes: data["durationMinutes"] as? Int ?? 60)
        case "keepSeparate":
            return (data["title"] as? String).map { .setExplicitPreference(key: Activities.separatePrefix + $0.lowercased(), value: "ja") }

        // Existing entries (EntryTalk). The id comes from the device, never from a model.
        case "updateEvent":
            guard let id = id("eventID"),
                  let base = (data["date"] as? String).flatMap({ DateFormatter.isoDate.date(from: $0) }) else { return nil }
            var changes = EventChanges(title: (data["title"] as? String).map { .set($0) } ?? .unchanged)
            if data["isAllDay"] as? Bool == true {
                changes.startTime = .set(cal.startOfDay(for: base))
                changes.endTime = .set(CalendarEvent.endOfDay(lastDay(data, from: base)))
            } else {
                guard let s = cal.date(bySettingHour: data["startHour"] as? Int ?? 9, minute: data["startMinute"] as? Int ?? 0, second: 0, of: base),
                      let e = cal.date(bySettingHour: data["endHour"] as? Int ?? 10, minute: data["endMinute"] as? Int ?? 0, second: 0, of: base) else { return nil }
                changes.startTime = .set(s)
                changes.endTime = .set(e <= s ? cal.date(byAdding: .day, value: 1, to: e) ?? e : e)
                if let prep = data["prepMinutes"] as? Int { changes.prepTimeMinutes = prep > 0 ? .set(prep) : .clear }
            }
            changes.allowsSleepHours = data["allowSleepHours"] as? Bool ?? false
            if let place = data["location"] as? String { changes.location = place.isEmpty ? .clear : .set(place) }
            return .updateEvent(id: id, changes: changes)
        case "deleteEvent":        return id("eventID").map { .deleteEvent(id: $0) }
        case "completeTask":       return id("taskID").map { .completeTask(id: $0) }
        case "deleteTask":         return id("taskID").map { .deleteTask(id: $0) }
        case "deleteRoutine":      return id("routineID").map { .deleteRoutine(id: $0) }
        case "completeOccurrence": return id("occurrenceID").map { .completeOccurrence(id: $0, minutes: data["durationMinutes"] as? Int) }
        case "skipOccurrences":
            let ids = (data["occurrenceIDs"] as? [String] ?? []).compactMap(UUID.init(uuidString:))
            return ids.isEmpty ? nil : .skipOccurrences(ids: ids)
        case "pauseRoutines":
            let ids = (data["routineIDs"] as? [String] ?? []).compactMap(UUID.init(uuidString:))
            return ids.isEmpty ? nil : .batch(ids.map { .setRoutineActive(id: $0, active: false) })
        case "moveToTomorrow":
            let ids = (data["occurrenceIDs"] as? [String] ?? []).compactMap(UUID.init(uuidString:))
            return ids.isEmpty ? nil : .moveToTomorrow(ids: ids)
        case "batch":
            // Every line must make sense, or nothing is saved.
            let commands = (data["items"] as? [String] ?? []).map(buildCommand)
            guard !commands.isEmpty, commands.allSatisfy({ $0 != nil }) else { return nil }
            return .batch(commands.compactMap { $0 })
        case "createEvents":
            let slots = (data["events"] as? [[String: Double]] ?? []).compactMap { slot -> (start: Date, end: Date)? in
                guard let start = slot["start"], let end = slot["end"], end > start else { return nil }
                return (Date(timeIntervalSince1970: start), Date(timeIntervalSince1970: end))
            }
            return slots.isEmpty ? nil : .createEvents(title: data["title"] as? String ?? "Termin", slots: slots)
        case "repeatEvent":
            guard let id = id("eventID"), let recurrence = (data["recurrence"] as? String).flatMap(EventRecurrence.init(rawValue:)) else { return nil }
            return .repeatEvent(id: id, changes: EventChanges(), recurrence: recurrence)
        case "muteHints":
            return (data["kind"] as? String).flatMap(HintKind.init(rawValue:)).map { .setExplicitPreference(key: $0.mutedKey, value: "aus") }
        case "skipOccurrence":     return id("occurrenceID").map { .skipOccurrence(id: $0, reason: nil) }
        case "moveOccurrence":
            guard let id = id("occurrenceID"), let base = (data["date"] as? String).flatMap({ DateFormatter.isoDate.date(from: $0) }),
                  let start = cal.date(bySettingHour: data["startHour"] as? Int ?? 9, minute: data["startMinute"] as? Int ?? 0, second: 0, of: base) else { return nil }
            return .rescheduleOccurrence(id: id, newDate: start)
        case "updateTask":
            guard let id = id("taskID") else { return nil }
            let due = dueTime(data, on: (data["dueDate"] as? String).flatMap { DateFormatter.isoDate.date(from: $0) })
            return .updateTask(id: id, changes: TaskChanges(
                title: (data["title"] as? String).map { .set($0) } ?? .unchanged,
                dueDate: due.date.map { .set($0) } ?? .clear, dueTimeIncluded: .set(due.timed)))

        case "startRecoveryDay":
            return .startRecoveryDay(date: now())

        case "setSleepWindow":
            let bedH = data["bedtimeHour"]   as? Int ?? 23
            let bedM = data["bedtimeMinute"] as? Int ?? 0
            let wakH = data["wakeHour"]      as? Int ?? 7
            let wakM = data["wakeMinute"]    as? Int ?? 0
            guard let bed  = cal.date(bySettingHour: bedH, minute: bedM, second: 0, of: now()),
                  let wake = cal.date(bySettingHour: wakH, minute: wakM, second: 0, of: now())
            else { return nil }
            return .setSleepWindow(bedtime: bed, wakeTime: wake)

        default:
            return nil
        }
    }

    /// Last day of a whole-day entry; anything missing, earlier or longer than a year = one day.
    private func lastDay(_ data: [String: Any], from first: Date) -> Date {
        guard let last = (data["endDate"] as? String).flatMap({ DateFormatter.isoDate.date(from: $0) }),
              last > first, last.timeIntervalSince(first) < 366 * 86_400 else { return first }
        return last
    }

    /// „15 Uhr" without a day means today, or tomorrow if that has passed.
    /// diese Woche, naechste Woche, bis ... ; nil for a task on one day.
    static func taskWindow(_ within: String?, until: Date?, now: Date = .now) -> (start: Date, end: Date)? {
        let cal = Calendar.current
        switch within {
        case "thisWeek": return TaskWindow.thisWeek(from: now)
        case "nextWeek": return TaskWindow.nextWeek(from: now)
        case "until":
            guard let until, cal.startOfDay(for: until) >= cal.startOfDay(for: now) else { return nil }
            return (cal.startOfDay(for: now), cal.startOfDay(for: until))
        default: return nil
        }
    }

    private func dueTime(_ data: [String: Any], on date: Date?) -> (date: Date?, timed: Bool) {
        guard let hour = data["dueHour"] as? Int, (0...23).contains(hour) else { return (date, false) }
        let cal = Calendar.current
        let due = cal.date(bySettingHour: hour, minute: data["dueMinute"] as? Int ?? 0, second: 0, of: date ?? now())
        if date == nil, let due, due < now() { return (cal.date(byAdding: .day, value: 1, to: due), true) }
        return (due ?? date, due != nil)
    }

    /// Resolves the routine the user referred to. The AI context is anonymised
    /// (no titles reach Gemini), so the AI echoes whatever the user typed —
    /// which may be the exact title, a fragment ("Lernen" for "Lernroutine"),
    /// or a category name in either language.
    private func resolveRoutine(named name: String?) -> Routine? {
        guard let raw = name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else { return nil }
        let routines = ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? [])
            .filter { $0.isActive }

        if let exact = routines.first(where: { $0.title.lowercased() == raw }) { return exact }

        // Stem match: "Lernroutine" must find the routine titled "Lernen", so the
        // generic word "Routine" is stripped before comparing ("lernroutine" → "lern").
        func stem(_ s: String) -> String {
            var out = s.lowercased()
            for noise in ["routine", "-", " "] {
                out = out.replacingOccurrences(of: noise, with: "")
            }
            return out
        }
        let query = stem(raw)
        if !query.isEmpty, let partial = routines.first(where: {
            let title = stem($0.title)
            return !title.isEmpty && (title.contains(query) || query.contains(title))
        }) { return partial }

        let categoryAliases: [String: RoutineCategory] = [
            "learning": .learning, "lernen": .learning, "lern": .learning,
            "sport": .sport,
            "sleep": .sleep, "schlaf": .sleep,
            "skincare": .skincare, "hautpflege": .skincare,
            "nutrition": .nutrition, "ernährung": .nutrition, "essen": .nutrition
        ]
        if let category = categoryAliases.first(where: { raw.contains($0.key) || query.contains($0.key) })?.value {
            return routines.first(where: { $0.category == category })
        }
        return nil
    }

    // MARK: - Private helpers

    /// Every change goes through CommandHandler, on the chat's clock.
    private func handler() -> CommandHandler { CommandHandler(modelContext: modelContext, now: now) }

    private func applyResponse(_ parsed: ParsedAIResponse, to userText: String) {
        switch parsed.outputType {
        case .interpretation:
            lastAssistantMessage = parsed.content
            phase = .idle

        case .clarification:
            currentClarification = parsed.content
            quickReplies = parsed.options
            phase = .clarifying

        case .proposal:
            if let raw = parsed.proposalJSON {
                let json = withRightDay(raw, for: userText)
                if applyRoutineProposal(json, to: userText) { return }
                if let change = correction(of: json, for: userText) {
                    replacedProposalJSON = json
                    offer(change.text, change.json)
                    return
                }
                // V2-S8: an uncertain reading is offered as a question. The words come from the data,
                // so the card never says „Freitag" while Saturday is entered.
                let isUnsure = json.contains("\"unsure\":true")
                // The model answers one thing; what else the message held stays on the card (R1-10).
                if !isUnsure, let rest = SimpleEntry.complement(of: json, text: userText, now: now()) {
                    offer(items: [rest.place.map { SimpleEntry.adding(place: $0, to: json) } ?? json] + rest.items, unread: rest.unread)
                    return
                }
                currentProposal     = (isUnsure ? "Ich bin mir nicht sicher. Meinst du das so? " : "") + (ProposalDraft(json: json, now: now())?.summary ?? parsed.content)
                pendingProposalJSON  = json
                phase = .awaitingConsent
            } else {
                // AI sent [PROPOSAL] without [PROPOSAL_DATA] — treat as interpretation
                lastAssistantMessage = parsed.content
                phase = .idle
            }

        case .explanation:
            currentExplanation = parsed.content
            phase = .blocked
        }
    }

    /// What the model says about routines, checked against those that exist. False = show it as it is.
    private func applyRoutineProposal(_ json: String, to userText: String) -> Bool {
        guard let data = Self.object(json), let type = data["type"] as? String else { return false }
        let saysTime = RoutineTalk.clock(in: userText) != nil || userText.lowercased().firstMatch(of: /uhr|halb|viertel|mittag|früh|abend|morgens|gegen/) != nil
        let saysLength = RoutineTalk.clock(in: userText)?.minutes != nil || userText.lowercased().firstMatch(of: /minute|\bmin\b|stunde|\bstd\b|\dh\b/) != nil
        /// Times and lengths nobody mentioned are left out (they came from a turned-down proposal).
        func spoken(_ data: [String: Any]) -> RoutineWish {
            var wish = wish(of: data)
            if !saysTime { wish.hour = nil; wish.minute = nil }
            if !saysLength { wish.minutes = nil }
            if let start = DayWords.start(in: userText, now: now()) { wish.startDate = start }
            return wish
        }
        // One day only: never the whole routine.
        let isStart = DayWords.start(in: userText, now: now()) != nil
        if ["updateRoutine", "createRoutine"].contains(type), !isStart, let day = DayWords.single(in: userText, now: now()),
           let routine = resolveRoutine(named: data["routineTitle"] as? String ?? data["title"] as? String) {
            guard let clock = RoutineTalk.clock(in: userText) ?? (saysTime ? (data["preferredTimeHour"] as? Int).map { ($0, data["preferredTimeMinute"] as? Int ?? 0, data["durationMinutes"] as? Int) } : nil) else {
                currentClarification = "Um wie viel Uhr möchtest du „\(routine.title)“ am \(DayWords.label(day)) machen?"
                phase = .clarifying
                return true
            }
            let title = type == "updateRoutine" ? data["title"] as? String : nil
            guard let once = RoutineTalk.once(routine, title: title ?? routine.title, day: day, hour: clock.0, minute: clock.1, minutes: clock.2 ?? routine.durationMinutes, now: now()) else { return false }
            offer(once.text, once.json)
            return true
        }
        if type == "updateRoutine", data["routineID"] == nil {
            let name = data["routineTitle"] as? String ?? data["title"] as? String
            guard let routine = resolveRoutine(named: name) else {
                currentClarification = "Eine Routine „\(name ?? "")“ finde ich nicht. Soll ich eine neue anlegen?"
                quickReplies = ["Neue Routine"]
                phase = .clarifying
                return true
            }
            guard let change = RoutineTalk.proposal(spoken(data), for: routine, modelContext: modelContext, now: now()) else { return false }
            offer(change.text, change.json)
            return true
        }
        guard type == "createRoutine" else { return false }
        // „Alle zwei Wochen" and the like do not exist for routines: ask instead of guessing „täglich".
        if !RoutineSetup.hasRhythm(data) {
            var wish = RoutineSetup.wish(from: data)
            RoutineSetup.read(userText, into: &wish, now: now())
            apply(RoutineSetup.ask(RoutineSetupState(queue: [wish]), modelContext: modelContext))
            return true
        }
        guard let title = (data["title"] as? String)?.lowercased(), let same = activeRoutines.first(where: { $0.title.lowercased() == title }),
              let change = RoutineTalk.proposal(spoken(data), for: same, modelContext: modelContext, now: now()) else { return false }
        replacedProposalJSON = json
        offer(change.text, change.json)
        return true
    }

    private func fail(_ message: String) {
        lastError = message
        lastAssistantMessage = message
        phase = .idle
    }

    private func clearTransientState() {
        isEditingProposal   = false
        proposalNote        = nil
        quickReplies        = []
        lastReplyIsLocalOnly = false
        currentProposal     = nil
        currentClarification = nil
        currentExplanation  = nil
        pendingProposalJSON  = nil
        replacedProposalJSON = nil
        lastError           = nil
        lastAssistantMessage = nil
    }

    private func aiPhase(for phase: OrchestratorPhase) -> SystemPhase {
        switch phase {
        case .idle:            return .idle
        case .interpreting:    return .interpreting
        case .clarifying:      return .clarifying
        case .proposing:       return .proposing
        case .awaitingConsent: return .awaitingConsent
        case .executing:       return .interpreting
        case .blocked:         return .blocked
        }
    }
}
