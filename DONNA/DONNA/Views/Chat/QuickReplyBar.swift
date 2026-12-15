import SwiftUI
import SwiftData

/// Tappable answers above the composer. Shows the check-in's options, or the offer to
/// start one while the weekly summary is the latest message. Typing always works too.
struct QuickReplyBar: View {
    let replies: [String]
    let onPick: (String) -> Void

    @Query private var latest: [ChatMessage]

    init(replies: [String], onPick: @escaping (String) -> Void) {
        self.replies = replies
        self.onPick = onPick
        var descriptor = FetchDescriptor<ChatMessage>(
            predicate: #Predicate { !$0.isBriefing },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        _latest = Query(descriptor)
    }

    private var shown: [String] {
        if !replies.isEmpty { return replies }
        return latest.first.map(ProactiveMonitor.isWeeklySummary) == true ? [WeeklyCheckIn.startLabel] : []
    }

    var body: some View {
        if !shown.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(shown, id: \.self) { reply in
                        Button { onPick(reply) } label: {
                            Text(reply)
                                .font(.callout)
                                .lineLimit(1)
                                .foregroundStyle(DS.Colors.warmAccent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(DS.Colors.warmAccent.opacity(0.15), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, DS.Spacing.horizontal)
            }
            // Fixed height, not fixedSize: see BriefingCardView for what that breaks.
            .frame(height: 34)
            .padding(.top, 10)
        }
    }
}
