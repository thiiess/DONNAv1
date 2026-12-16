import Foundation

/// Countdown from half an hour before an event (V2-S9). iOS 26 starts it by itself at that
/// time; DONNA only has to have been open at some point before.
@MainActor
enum LiveActivities {
    static let key = "donna_live_activity"
    static let leadMinutes = 30.0

    /// The next two events that have not started yet, within the next twelve hours.
    static func candidates(in plan: DayPlan, now: Date) -> [DayPlan.Item] {
        Array(plan.items.filter { $0.kind == .event && $0.hasTime && $0.start > now && $0.start < now.addingTimeInterval(12 * 3600) }
            .sorted { $0.start < $1.start }.prefix(2))
    }
}

#if os(iOS)
import ActivityKit

extension LiveActivities {
    static func sync(_ plan: DayPlan, now: Date = Date()) {
        let isOn = UserDefaults.standard.object(forKey: key) as? Bool ?? true
        let wanted = isOn && ActivityAuthorizationInfo().areActivitiesEnabled ? candidates(in: plan, now: now) : []
        var running = Set<UUID>()
        for activity in Activity<NextUpAttributes>.activities {
            let state = activity.content.state
            let isCurrent = wanted.contains { $0.id == activity.attributes.entryID && $0.title == state.title && $0.start == state.start && $0.end == state.end }
            // One that has begun stays until its event is over.
            let isGoing = isOn && state.start <= now && state.end > now && plan.items.contains { $0.id == activity.attributes.entryID }
            if isCurrent || isGoing {
                running.insert(activity.attributes.entryID)
            } else {
                Swift.Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
        }
        for item in wanted where !running.contains(item.id) {
            let attributes = NextUpAttributes(entryID: item.id, accentHex: plan.accentHex)
            let content = ActivityContent(state: NextUpAttributes.ContentState(title: item.title, start: item.start, end: item.end), staleDate: item.start)
            let begin = item.start.addingTimeInterval(-leadMinutes * 60)
            do {
                if begin <= now {
                    _ = try Activity.request(attributes: attributes, content: content)
                } else {
                    _ = try Activity.request(attributes: attributes, content: content, pushType: nil, style: .standard,
                                             alertConfiguration: AlertConfiguration(title: "\(item.title)", body: "Beginnt um \(DayPlan.clock(item.start)).", sound: .default),
                                             start: begin)
                }
            } catch {
                #if DEBUG
                print("[DEBUG] LiveActivities: \(error)")
                #endif
            }
        }
    }
}
#endif
