import SwiftUI
import SwiftData

// MARK: - ChatView

struct ChatView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var session = ChatSession.shared
    @State private var inputText = ""
    @State private var router = AppRouter.shared
    @State private var speech = SpeechInput()
    /// What was typed before speaking started.
    @State private var typedBefore = ""
    /// The message being rewritten.
    @State private var editedMessage: UUID?
    @FocusState private var isComposing: Bool

    private var orchestrator: InteractionOrchestrator? { session.orchestrator }
    private var isSending: Bool { session.isSending }

    var body: some View {
        #if os(iOS)
        NavigationStack { chat.donnaTitle("DONNA") }
        #else
        chat.navigationTitle("DONNA")
        #endif
    }

    private var chat: some View {
        VStack(spacing: 0) {
            BriefingCardView()
            // Not while typing (on a phone the keyboard needs the room), and one question at a time.
            // The find of the week lives in „Routinen" and the sky; the chat keeps only the question (R1-19).
            if !hidesQuestion, orchestrator?.phase != .awaitingConsent {
                // The question gets its room first; the messages below scroll (largest text).
                OpenQuestionCard().layoutPriority(1)
            }

            if let orchestrator {
                ChatMessageList(orchestrator: orchestrator, isSending: isSending) { action, message in
                    if let text = orchestrator.perform(action, on: message) { send(text) }
                } onEdit: { message in
                    editedMessage = message.id
                    inputText = message.content
                    isComposing = true
                } onRegenerate: { message in
                    ask(message.content, insteadOf: message.id)
                }

                Divider()
            } else {
                Spacer()
                Divider()
            }

            if isSending {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("DONNA denkt …")
                        .font(.caption)
                        .foregroundStyle(DS.Colors.textSecondary)
                    Spacer()
                    Button {
                        session.sendTask?.cancel()
                    } label: {
                        Label("Stopp", systemImage: "stop.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DS.Colors.warmAccent)
                    }
                    .buttonStyle(.plain)
                    #if os(macOS)
                    .keyboardShortcut(.escape, modifiers: [])
                    #endif
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                .padding(.vertical, 6)
            }

            if let orchestrator, !isSending, orchestrator.phase != .awaitingConsent {
                QuickReplyBar(replies: quickReplies(orchestrator), onPick: send)
            }

            if editedMessage != nil {
                chip("Nachricht bearbeiten", closeLabel: "Nicht bearbeiten") { editedMessage = nil; inputText = "" }
            } else if let subject = router.subject {
                chip("Es geht um „\(subject.title)“", closeLabel: "Thema entfernen") { router.subject = nil }
            }

            if let problem = speech.problem {
                Text(problem)
                    .font(.callout)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, DS.Spacing.horizontal)
                    .padding(.top, 10)
            }

            // Composer: one soft field with the send button inside — DONNA's own, not a
            // stock rounded-border field. It grows with the text, then scrolls.
            HStack(alignment: .bottom, spacing: 8) {
                TextField(prompt, text: $inputText, axis: .vertical)
                    .lineLimit(1...6)
                    .textFieldStyle(.plain)
                    .focused($isComposing)
                    .disabled(isComposerLocked)
                    #if os(macOS)
                    // Return sends, Shift+Return starts a new line.
                    .onKeyPress(keys: [.return]) { press in
                        if press.modifiers.contains(.shift) {
                            // At the cursor; without a key window at the end.
                            if !NSApp.sendAction(#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), to: nil, from: nil) { inputText += "\n" }
                        } else {
                            handleSend()
                        }
                        return .handled
                    }
                    #else
                    .submitLabel(.send)
                    // A field with several lines types a line break instead of sending.
                    .onChange(of: inputText) { old, new in
                        guard let text = Self.textBeforeReturn(old: old, new: new) else { return }
                        inputText = text
                        handleSend()
                    }
                    #endif
                    .padding(.leading, 16)
                    .padding(.vertical, 10)

                Button { toggleSpeech() } label: {
                    Image(systemName: speech.isListening ? "waveform" : "mic")
                        .font(.body.weight(.medium))
                        // Both icons keep to their 32 pt, so they never overlap at the largest text.
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .symbolEffect(.variableColor.iterative, isActive: speech.isListening)
                        .foregroundStyle(speech.isListening ? DS.Colors.warmAccent : DS.Colors.textSecondary)
                        .frame(width: 32, height: 32)
                        // The picture stays 32 pt, the touch area is 44 pt (R3-21).
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isComposerLocked)
                .help(speech.isListening ? "Aufnahme beenden" : "Sprechen statt tippen")
                .accessibilityLabel(speech.isListening ? "Aufnahme beenden" : "Sprechen statt tippen")

                Button { handleSend() } label: {
                    Image(systemName: "arrow.up")
                        .font(.body.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .foregroundStyle(canSend ? DS.Colors.onAccent : DS.Colors.textTertiary)
                        .frame(width: 32, height: 32)
                        .background(canSend ? DS.Colors.warmAccent : DS.Colors.backgroundSecondary, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Senden")
            }
            .background(DS.Colors.backgroundTertiary, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(DS.Colors.warmAccent.opacity(0.25), lineWidth: 1))
            .padding(.horizontal, DS.Spacing.horizontal)
            .padding(.vertical, 12)
        }
        .background(DS.Colors.appBackground)
        .task {
            if session.orchestrator == nil {
                session.orchestrator = InteractionOrchestrator(modelContext: modelContext)
                #if DEBUG
                // `-donna_say "…"` in demo mode: sends a sentence right away (screenshots).
                if TestEnvironment.isDemo, let text = UserDefaults.standard.string(forKey: "donna_say") { send(text) }
                #endif
            }
        }
        .onAppear {
            markAllAssistantMessagesRead()
        }
        .onDisappear { speech.stop() }
        #if os(iOS)
        // A card with buttons needs the room, and the tab bar sits behind the keyboard.
        .onChange(of: session.orchestrator?.phase) { _, phase in if phase == .awaitingConsent { isComposing = false } }
        #endif
        .onChange(of: router.pendingText, initial: true) { _, _ in sendPending() }
        .onChange(of: session.orchestrator == nil) { _, _ in sendPending() }
        .onChange(of: speech.text) { _, spoken in
            guard !spoken.isEmpty else { return }
            inputText = typedBefore.isEmpty ? spoken : typedBefore + " " + spoken
        }
    }

    private func quickReplies(_ orchestrator: InteractionOrchestrator) -> [String] {
        if orchestrator.quickReplies.isEmpty, let subject = router.subject { return EntryTalk.quickReplies(for: subject.kind) }
        return orchestrator.quickReplies
    }

    /// What the next message is about („DONNA fragen" in a detail view, or an older message).
    private func chip(_ title: String, closeLabel: String, close: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.callout)
                .foregroundStyle(DS.Colors.textPrimary)
                .lineLimit(1)
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(DS.Colors.textTertiary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(closeLabel)
        }
        .padding(.leading, 12)
        .background(DS.Colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.chip))
        .padding(.horizontal, DS.Spacing.horizontal)
        .padding(.top, 10)
    }

    private var hidesQuestion: Bool {
        #if os(iOS)
        isComposing
        #else
        false
        #endif
    }

    private var isComposerLocked: Bool { isSending || orchestrator == nil }

    private var prompt: String {
        if speech.isListening { return "Ich höre zu …" }
        // Largest text (before run 3): a short placeholder, the long one took two lines.
        let large = typeSize.isAccessibilitySize
        guard let orchestrator, orchestrator.phase == .awaitingConsent else { return large ? "Nachricht" : "Schreib an DONNA …" }
        return orchestrator.makeProposalDraft() == nil || large ? "Ja oder nein" : "Ja, nein oder „lieber später“"
    }

    private func sendPending() {
        guard let text = router.pendingText, orchestrator != nil else { return }
        router.pendingText = nil
        send(text)
    }

    private func toggleSpeech() {
        typedBefore = inputText.trimmingCharacters(in: .whitespaces)
        Swift.Task { await speech.toggle() }
    }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespaces).isEmpty && !isComposerLocked
    }

    /// The text to send if exactly one line break was typed; nil for anything else, such as
    /// pasted lines. The keyboard may correct the last word in the same step.
    static func textBeforeReturn(old: String, new: String) -> String? {
        let breaks = new.filter(\.isNewline).count - old.filter(\.isNewline).count
        guard breaks == 1, new.count > old.count, new.count - old.count <= 20 else { return nil }
        if new.last?.isNewline == true { return String(new.dropLast()) }
        // In the middle of the text.
        guard new.count == old.count + 1 else { return nil }
        let at = zip(old, new).prefix { $0 == $1 }.count
        return new[new.index(new.startIndex, offsetBy: at)].isNewline ? old : nil
    }

    private func handleSend() {
        guard canSend else { return }
        let text = inputText.trimmingCharacters(in: .whitespaces)
        speech.stop()
        inputText = ""
        if let id = editedMessage { ask(text, insteadOf: id) } else { send(text) }
    }

    /// Takes the last exchange back and asks again.
    private func ask(_ text: String, insteadOf id: UUID) {
        editedMessage = nil
        guard !isSending else { return }
        _ = CommandHandler(modelContext: modelContext).execute(.deleteMessages(from: id))
        orchestrator?.dropOpenReply()
        send(text)
    }

    private func send(_ text: String) {
        guard let orchestrator, !isSending else { return }
        session.isSending = true
        // A message while a proposal is open answers that proposal.
        if orchestrator.phase == .awaitingConsent {
            session.sendTask = Swift.Task { @MainActor in
                await orchestrator.answerProposal(text)
                session.isSending = false
                session.sendTask = nil
            }
            return
        }

        let allMessages = (try? modelContext.fetch(FetchDescriptor<ChatMessage>(sortBy: [SortDescriptor(\.timestamp)]))) ?? []
        // Error notices are stored as assistant messages; feeding them back to Gemini as
        // model turns would teach it to answer with error text, so they stay out of the history.
        var history = Array(allMessages.filter { !Self.isErrorNotice($0) && $0.tabRaw == nil }.suffix(30))

        // „Nochmal versuchen": the sentence is already in the chat, it is only sent again.
        let input: String
        if let again = orchestrator.retry(for: text) {
            input = again
            if let last = history.last, last.role == .user, last.content == again { history.removeLast() }
        } else {
            input = text
            _ = CommandHandler(modelContext: modelContext).execute(.postUserMessage(content: text, isLocalOnly: orchestrator.staysLocal(text)))
        }

        session.sendTask = Swift.Task { @MainActor in
            await orchestrator.process(userInput: input, conversationHistory: history)
            persistAssistantResponse(orchestrator: orchestrator)
            session.isSending = false
            session.sendTask = nil
        }
    }

    private static let errorNoticePrefixes = [
        "Serverfehler", "DONNA ist", "Netzwerkfehler", "API-Schlüssel", "Ungültige", "Gerade erreiche ich", "Gerade ist kein Internet"
    ]

    private static func isErrorNotice(_ message: ChatMessage) -> Bool {
        guard message.role == .assistant else { return false }
        return errorNoticePrefixes.contains { message.content.hasPrefix($0) }
    }

    private func persistAssistantResponse(orchestrator: InteractionOrchestrator) {
        let content: String
        let outputType: AIOutputType
        switch orchestrator.phase {
        case .clarifying:
            content = orchestrator.currentClarification ?? ""
            outputType = .clarification
        case .awaitingConsent:
            content = orchestrator.currentProposal ?? ""
            outputType = .proposal
        case .blocked:
            content = orchestrator.currentExplanation ?? ""
            outputType = .explanation
        default:
            content = orchestrator.lastAssistantMessage ?? orchestrator.lastError ?? ""
            outputType = .interpretation
        }
        guard !content.isEmpty else { return }
        _ = CommandHandler(modelContext: modelContext)
            .execute(.postAssistantMessage(content: content, outputType: outputType, isLocalOnly: orchestrator.lastReplyIsLocalOnly))
    }

    private func markAllAssistantMessagesRead() {
        _ = CommandHandler(modelContext: modelContext).execute(.markAssistantMessagesRead)
        NotificationScheduler.shared.updateBadgeCount(modelContext: modelContext)
    }
}

// MARK: - ChatMessageList

private struct ChatMessageList: View {
    @Environment(\.modelContext) private var modelContext
    // Briefing messages are surfaced as a pinned card (BriefingCardView), so they are
    // excluded from the chronological feed to avoid a duplicate bubble.
    @Query(
        filter: #Predicate<ChatMessage> { !$0.isBriefing && $0.tabRaw == nil },
        sort: \ChatMessage.timestamp
    ) private var messages: [ChatMessage]
    let orchestrator: InteractionOrchestrator
    let isSending: Bool
    let onAction: (HintAction, ChatMessage) -> Void
    let onEdit: (ChatMessage) -> Void
    let onRegenerate: (ChatMessage) -> Void

    private var isWaiting: Bool { orchestrator.phase == .awaitingConsent }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// New things come in from below.
    private var arrival: AnyTransition { reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity) }

    /// The open proposal is shown as a card at the end, not a second time as a bubble.
    private var shown: [ChatMessage] {
        guard isWaiting, let question = messages.lastIndex(where: { $0.role == .user }) else { return messages }
        return Array(messages[...question])
    }

    var body: some View {
        let last = isSending ? nil : orchestrator.retractable(in: messages)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    if messages.isEmpty {
                        VStack(spacing: 8) {
                            Text("Hallo. Was beschäftigt dich heute?")
                                .font(DS.Typography.heading)
                                .foregroundStyle(DS.Colors.textPrimary)
                            Text("Schreib zum Beispiel „Zahnarzt morgen um 10“ oder „Verschieb Sport auf 18 Uhr“.")
                                .font(.callout)
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                        .multilineTextAlignment(.center)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(maxWidth: 340)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 64)
                    }
                    ForEach(shown) { message in
                        MessageBubble(message: message, onAction: { onAction($0, message) }, tool: tool(for: message, last: last))
                            .id(message.id)
                            .transition(arrival)
                    }
                    if isWaiting { ProposalCard(orchestrator: orchestrator).padding(.top, 4).transition(arrival) }
                }
                .animation(.spring(duration: 0.35), value: messages.count)
                .animation(.spring(duration: 0.35), value: isWaiting)
                .padding()
                Color.clear.frame(height: 1).id("bottom")
            }
            .onChange(of: messages.count) { _, _ in
                scrollToBottom(proxy: proxy)
                // The chat is on screen, so anything DONNA posts now has been seen —
                // otherwise the sidebar badge counts up while the user is reading.
                _ = CommandHandler(modelContext: modelContext).execute(.markAssistantMessagesRead)
                NotificationScheduler.shared.updateBadgeCount(modelContext: modelContext)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { scrollToBottom(proxy: proxy) }
            .onChange(of: isWaiting) { _, _ in scrollToBottom(proxy: proxy) }
            .onChange(of: orchestrator.isEditingProposal) { _, _ in scrollToBottom(proxy: proxy) }
            // Bounded viewport: without this the ScrollView can report its full
            // content height and drive the window to grow with the chat history.
            .frame(maxHeight: .infinity)
        }
    }

    private func tool(for message: ChatMessage, last: (question: ChatMessage, canRegenerate: Bool)?) -> (icon: String, label: String, run: () -> Void)? {
        guard let last else { return nil }
        if message.id == last.question.id { return ("pencil", "Nachricht bearbeiten", { onEdit(message) }) }
        if last.canRegenerate, message.id == messages.last?.id { return ("arrow.clockwise", "Neu antworten", { onRegenerate(last.question) }) }
        return nil
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        proxy.scrollTo("bottom", anchor: .bottom)
    }
}
