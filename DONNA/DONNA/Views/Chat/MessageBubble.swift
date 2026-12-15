import SwiftUI

struct MessageBubble: View {
    let message: ChatMessage
    var onAction: (HintAction) -> Void = { _ in }
    /// Edit or regenerate, on the last exchange only.
    var tool: (icon: String, label: String, run: () -> Void)?

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
                // An ordinary answer needs no label.
                if message.role == .assistant, message.outputType != .interpretation {
                    DonnaSectionHeader(message.outputType.badgeLabel)
                }

                Text(message.content)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(message.role == .user ? DS.Colors.warmAccent : DS.Colors.donnaBubbleBg)
                    .foregroundStyle(message.role == .user ? DS.Colors.onAccent : DS.Colors.textPrimary)
                    // Speech-bubble shape: the corner next to the speaker stays tight.
                    .clipShape(UnevenRoundedRectangle(
                        topLeadingRadius: 18,
                        bottomLeadingRadius: message.role == .assistant ? 4 : 18,
                        bottomTrailingRadius: message.role == .user ? 4 : 18,
                        topTrailingRadius: 18
                    ))
                    .overlay(alignment: .leading) {
                        // DONNA's messages carry a thin accent rule — her "letterhead".
                        if message.role == .assistant {
                            Capsule()
                                .fill(DS.Colors.warmAccent.opacity(0.7))
                                .frame(width: 2)
                                .padding(.vertical, 8)
                        }
                    }

                if let payload = HintPayload(message: message) {
                    FlowLayout(spacing: 8) {
                        ForEach(payload.actions, id: \.label) { action in
                            Button(action.label) { onAction(action) }
                                .buttonStyle(.donna(action == payload.actions.first && action.effect != .reject ? .primary : .secondary))
                        }
                    }
                    .padding(.vertical, 4)
                }

                HStack(spacing: 4) {
                    Text(message.timestamp, style: .time)
                        .font(.caption2)
                        .foregroundStyle(DS.Colors.textTertiary)
                    if let tool {
                        Button(action: tool.run) {
                            Image(systemName: tool.icon)
                                .font(.caption)
                                .foregroundStyle(DS.Colors.textSecondary)
                                .frame(width: 32, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(tool.label)
                        .accessibilityLabel(tool.label)
                    }
                }
            }

            if message.role == .assistant { Spacer(minLength: 40) }
        }
        .padding(.horizontal, 4)
    }
}

extension AIOutputType {
    var badgeLabel: String {
        switch self {
        case .interpretation: return "Einschätzung"
        case .clarification:  return "Rückfrage"
        case .proposal:       return "Vorschlag"
        case .explanation:    return "Erklärung"
        }
    }
}
