import SwiftData
import SwiftUI

/// A hint where it belongs: above the calendar, the routines or the tasks instead of in the chat.
struct HintCard: View {
    let tab: AppTab
    /// Opens the day the hint is about.
    var onShow: ((Date) -> Void)?
    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<ChatMessage> { $0.tabRaw != nil && $0.actionsJSON != nil }, sort: \ChatMessage.timestamp, order: .reverse)
    private var waiting: [ChatMessage]

    var body: some View {
        if let message = waiting.first(where: { $0.tabRaw == tab.rawValue && HintPayload(message: $0) != nil }), let payload = HintPayload(message: message) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lightbulb").foregroundStyle(DS.Colors.warmAccent)
                    Text(message.content).font(.callout).foregroundStyle(DS.Colors.textPrimary)
                }
                FlowLayout(spacing: 8) {
                    if let day = payload.day, let onShow { Button("Zeigen") { onShow(day) }.buttonStyle(.donna(.secondary)) }
                    // „Kalender öffnen" makes no sense inside the calendar.
                    ForEach(payload.actions.filter { !($0.effect == .open && $0.value == tab.rawValue) }, id: \.label) { action in
                        Button(action.label) { run(action, message) }
                            .buttonStyle(.donna(action == payload.actions.first && action.effect == .command ? .primary : .secondary))
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: 560, alignment: .leading)
            .background(DS.Colors.backgroundTertiary, in: RoundedRectangle(cornerRadius: DS.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card).stroke(DS.Colors.warmAccent.opacity(0.35), lineWidth: 1))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DS.Spacing.horizontal)
            .padding(.vertical, 6)
        }
    }

    private func run(_ action: HintAction, _ message: ChatMessage) {
        let orchestrator = ChatSession.shared.orchestrator ?? InteractionOrchestrator(modelContext: modelContext)
        withAnimation(DS.animation) {
            if let text = orchestrator.perform(action, on: message) { AppRouter.shared.say(text) }
        }
    }
}

/// How many hints wait on a tab (never more than one at a time is posted).
struct HintBadge: ViewModifier {
    let tab: AppTab
    @Query(filter: #Predicate<ChatMessage> { $0.tabRaw != nil && $0.actionsJSON != nil }) private var waiting: [ChatMessage]
    var count: Int { waiting.filter { $0.tabRaw == tab.rawValue && HintPayload(message: $0) != nil }.count }

    func body(content: Content) -> some View {
        #if os(iOS)
        content.badge(count)
        #else
        HStack(spacing: 6) {
            content
            if count > 0 { Circle().fill(DS.Colors.warmAccent).frame(width: 7, height: 7).accessibilityLabel("Ein Hinweis wartet") }
        }
        #endif
    }
}
