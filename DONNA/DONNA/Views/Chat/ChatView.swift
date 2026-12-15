import SwiftUI
import SwiftData

// MARK: - ChatView

struct ChatView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var session = ChatSession.shared
    @State private var inputText = ""
    @State private var router = AppRouter.shared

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

            if let orchestrator {
                ChatMessageList(orchestrator: orchestrator) { action, message in
                    if let text = orchestrator.perform(action, on: message) { send(text) }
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

            if let subject = router.subject {
                subjectChip(subject)
            }

            // Composer: one soft capsule with the send button inside — DONNA's own, not a
            // stock rounded-border field.
            HStack(spacing: 8) {
                // Single line on purpose: a vertical-axis field turns Return into a newline.
                TextField("Schreib an DONNA …", text: $inputText)
                    .textFieldStyle(.plain)
                    .disabled(isSending || orchestrator == nil || orchestrator?.phase == .awaitingConsent)
                    .onSubmit { handleSend() }
                    .padding(.leading, 16)
                    .padding(.vertical, 10)

                Button { handleSend() } label: {
                    Image(systemName: "arrow.up")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(canSend ? DS.Colors.onAccent : DS.Colors.textTertiary)
                        .frame(width: 32, height: 32)
                        .background(canSend ? DS.Colors.warmAccent : DS.Colors.backgroundSecondary, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .padding(.trailing, 6)
                .accessibilityLabel("Senden")
            }
            .background(DS.Colors.backgroundTertiary, in: Capsule())
            .overlay(Capsule().stroke(DS.Colors.warmAccent.opacity(0.25), lineWidth: 1))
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
    }

    private func quickReplies(_ orchestrator: InteractionOrchestrator) -> [String] {
        if orchestrator.quickReplies.isEmpty, let subject = router.subject { return EntryTalk.quickReplies(for: subject.kind) }
        return orchestrator.quickReplies
    }

    /// What the next message is about („DONNA fragen" in a detail view).
    private func subjectChip(_ subject: ChatSubject) -> some View {
        HStack(spacing: 8) {
            Text("Es geht um „\(subject.title)“")
                .font(.callout)
                .foregroundStyle(DS.Colors.textPrimary)
                .lineLimit(1)
            Spacer()
            Button { router.subject = nil } label: {
                Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(DS.Colors.textTertiary)
                    .frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thema entfernen")
        }
        .padding(.leading, 12)
        .background(DS.Colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.chip))
        .padding(.horizontal, DS.Spacing.horizontal)
        .padding(.top, 10)
    }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespaces).isEmpty &&
        !isSending &&
        orchestrator != nil &&
        orchestrator?.phase != .awaitingConsent
    }

    private func handleSend() {
        guard canSend else { return }
        let text = inputText.trimmingCharacters(in: .whitespaces)
        inputText = ""
        send(text)
    }

    private func send(_ text: String) {
        guard let orchestrator, !isSending, orchestrator.phase != .awaitingConsent else { return }
        session.isSending = true

        let allMessages = (try? modelContext.fetch(FetchDescriptor<ChatMessage>(sortBy: [SortDescriptor(\.timestamp)]))) ?? []
        // Error notices are stored as assistant messages; feeding them back to Gemini as
        // model turns would teach it to answer with error text, so they stay out of the history.
        let history = Array(allMessages.filter { !Self.isErrorNotice($0) }.suffix(30))

        _ = CommandHandler(modelContext: modelContext).execute(.postUserMessage(content: text, isLocalOnly: orchestrator.staysLocal(text)))

        session.sendTask = Swift.Task { @MainActor in
            await orchestrator.process(userInput: text, conversationHistory: history)
            persistAssistantResponse(orchestrator: orchestrator)
            session.isSending = false
            session.sendTask = nil
        }
    }

    private static let errorNoticePrefixes = [
        "Serverfehler", "DONNA ist", "Netzwerkfehler", "API-Schlüssel", "Ungültige"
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
        filter: #Predicate<ChatMessage> { !$0.isBriefing },
        sort: \ChatMessage.timestamp
    ) private var messages: [ChatMessage]
    let orchestrator: InteractionOrchestrator
    let onAction: (HintAction, ChatMessage) -> Void

    private var isWaiting: Bool { orchestrator.phase == .awaitingConsent }

    /// The open proposal is shown as a card at the end, not a second time as a bubble.
    private var shown: [ChatMessage] {
        guard isWaiting, let question = messages.lastIndex(where: { $0.role == .user }) else { return messages }
        return Array(messages[...question])
    }

    var body: some View {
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
                        .frame(maxWidth: 340)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 64)
                    }
                    ForEach(shown) { message in
                        MessageBubble(message: message) { onAction($0, message) }
                            .id(message.id)
                    }
                    if isWaiting { ProposalCard(orchestrator: orchestrator).padding(.top, 4) }
                }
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
            .onAppear { scrollToBottom(proxy: proxy) }
            .onChange(of: isWaiting) { _, _ in scrollToBottom(proxy: proxy) }
            .onChange(of: orchestrator.isEditingProposal) { _, _ in scrollToBottom(proxy: proxy) }
            // Bounded viewport: without this the ScrollView can report its full
            // content height and drive the window to grow with the chat history.
            .frame(maxHeight: .infinity)
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        proxy.scrollTo("bottom", anchor: .bottom)
    }
}
