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
            predicate: #Predicate { !$0.isBriefing && $0.tabRaw == nil },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        _latest = Query(descriptor)
    }

    private var shown: [String] {
        if !replies.isEmpty { return replies }
        if latest.isEmpty { return ["Was steht heute an?", "Was steht diese Woche an?"] }
        return latest.first.map(ProactiveMonitor.isWeeklySummary) == true ? [WeeklyCheckIn.startLabel] : []
    }

    var body: some View {
        if !shown.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(shown, id: \.self) { reply in
                        ChoiceChip(label: reply, isOn: false) { onPick(reply) }
                    }
                }
                .padding(.horizontal, DS.Spacing.horizontal)
            }
            // Fixed height, not fixedSize: see BriefingCardView for what that breaks.
            // 44: the chips' own minimum height (R1-13); larger text is capped so they stay whole.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(height: 44)
            .padding(.top, 10)
        }
    }
}
