#if os(iOS)
import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct LearnLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LearnAttributes.self) { context in
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    LearnText(state: context.state, isStale: context.isStale)
                    Spacer(minLength: 0)
                    LearnTimer(state: context.state, isStale: context.isStale).font(.title2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color(skyHex: context.attributes.accentHex))
                }
                LearnButton(id: context.attributes.entryID, state: context.state, accent: Color(skyHex: context.attributes.accentHex))
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.75))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let accent = Color(skyHex: context.attributes.accentHex)
            let icon = context.state.isPaused ? "cup.and.saucer.fill" : "book.fill"
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: icon).foregroundStyle(accent) }
                DynamicIslandExpandedRegion(.trailing) {
                    LearnTimer(state: context.state, isStale: context.isStale).font(.headline.monospacedDigit()).foregroundStyle(accent)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        LearnText(state: context.state, isStale: context.isStale)
                        Spacer()
                        LearnButton(id: context.attributes.entryID, state: context.state, accent: accent)
                    }
                }
            } compactLeading: {
                Image(systemName: icon).foregroundStyle(accent)
            } compactTrailing: {
                LearnTimer(state: context.state, isStale: context.isStale).font(.caption.monospacedDigit()).frame(maxWidth: 52).foregroundStyle(accent)
            } minimal: {
                Image(systemName: icon).foregroundStyle(accent)
            }
            .widgetURL(URL(string: "donna://calendar"))
        }
    }
}

private struct LearnText: View {
    let state: LearnAttributes.ContentState
    let isStale: Bool

    private var line: String {
        if state.end <= .now { return "Fertig für heute" }
        if state.isPaused { return isStale ? "Pause vorbei?" : "Pause seit \(DayPlan.clock(state.since))" }
        if state.isLastPart { return "bis \(DayPlan.clock(state.end)) Uhr" }
        return isStale ? "Zeit für eine Pause" : "Pause um \(DayPlan.clock(state.until))"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.title).font(.headline).lineLimit(1).privacySensitive()
            Text(line).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

private struct LearnTimer: View {
    let state: LearnAttributes.ContentState
    let isStale: Bool
    var body: some View {
        if !isStale, state.until > .now {
            Text(timerInterval: Date.now...state.until, countsDown: true).multilineTextAlignment(.trailing).frame(maxWidth: 84)
        }
    }
}

private struct LearnButton: View {
    let id: UUID
    let state: LearnAttributes.ContentState
    let accent: Color
    var body: some View {
        if state.end > .now {
            HStack(spacing: 10) {
            Button(intent: LearnPauseIntent(entryID: id, pause: !state.isPaused)) {
                Label(state.isPaused ? "Weiter" : "Pause", systemImage: state.isPaused ? "play.fill" : "pause.fill").font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(accent)
            .foregroundStyle(.black)
            Button(intent: LearnFinishIntent(entryID: id)) {
                Label("Fertig", systemImage: "checkmark").font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(.white)
            }
        }
    }
}
#endif
