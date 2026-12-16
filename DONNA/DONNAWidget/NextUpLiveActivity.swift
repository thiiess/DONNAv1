#if os(iOS)
import ActivityKit
import SwiftUI
import WidgetKit

struct NextUpLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NextUpAttributes.self) { context in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.title).font(.headline).lineLimit(1).privacySensitive()
                    Text("\(DayPlan.clock(context.state.start))–\(DayPlan.clock(context.state.end)) Uhr").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Countdown(state: context.state, isOver: context.isStale).font(.title2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color(skyHex: context.attributes.accentHex))
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.75))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let accent = Color(skyHex: context.attributes.accentHex)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "calendar").foregroundStyle(accent) }
                DynamicIslandExpandedRegion(.trailing) {
                    Countdown(state: context.state, isOver: context.isStale).font(.headline.monospacedDigit()).foregroundStyle(accent)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading) {
                        Text(context.state.title).font(.headline).lineLimit(1)
                        Text("\(DayPlan.clock(context.state.start))–\(DayPlan.clock(context.state.end)) Uhr").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: "calendar").foregroundStyle(accent)
            } compactTrailing: {
                Countdown(state: context.state, isOver: context.isStale).font(.caption.monospacedDigit()).frame(maxWidth: 44).foregroundStyle(accent)
            } minimal: {
                Image(systemName: "calendar").foregroundStyle(accent)
            }
            .widgetURL(URL(string: "donna://calendar"))
        }
    }
}

private struct Countdown: View {
    let state: NextUpAttributes.ContentState
    let isOver: Bool
    var body: some View {
        if isOver || state.start <= .now {
            Text("jetzt")
        } else {
            Text(timerInterval: Date.now...state.start, countsDown: true).multilineTextAlignment(.trailing)
        }
    }
}
#endif
