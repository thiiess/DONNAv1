import Foundation
import SwiftData
import WidgetKit

/// Keeps the sky widget in step with the data. Runs at the same points as
/// `NotificationScheduler.rescheduleAll`: after data commands, undo and on app start.
@MainActor
enum WidgetBridge {

    static func refresh(modelContext: ModelContext, now: Date = Date()) {
        LearnBoard.shared.sync(modelContext: modelContext, now: now)
        guard !TestEnvironment.isIsolated else { return }
        SkyReward.settle(modelContext: modelContext, now: now)
        let previous = SkySnapshot.load()
        let snapshot = makeSnapshot(modelContext: modelContext, previous: previous, now: now)
        #if DEBUG
        print("[DEBUG] WidgetBridge: stored \(previous?.recent.count ?? -1)+\(previous?.older ?? -1) stars, now \(snapshot.recent.count)+\(snapshot.older)")
        #endif
        let plan = makePlan(modelContext: modelContext, now: now)
        #if os(iOS)
        // Learning blocks have an activity of their own.
        var counted = plan
        counted.items.removeAll { LearnBoard.shared.session($0.id) != nil }
        LiveActivities.sync(counted, now: now)
        #endif
        guard snapshot != previous || plan != DayPlan.load() else { return }
        do {
            try snapshot.save()
            try plan.save()
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            #if DEBUG
            print("[DEBUG] WidgetBridge: could not write the sky — \(error)")
            #endif
        }
    }

    /// Today and the next two days, for the widget with titles.
    static func makePlan(modelContext: ModelContext, now: Date) -> DayPlan {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        guard let until = cal.date(byAdding: .day, value: 3, to: today) else { return DayPlan() }
        let theme = DONNATheme.current
        var items: [DayPlan.Item] = []
        for event in ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events {
            if event.isAnnual || event.spansWholeDay {
                for offset in 0..<3 {
                    guard let day = cal.date(byAdding: .day, value: offset, to: today), event.occurs(on: day) else { continue }
                    items.append(.init(id: event.id, title: event.title, start: day, end: day, hasTime: false, kind: .event))
                }
            } else if event.endTime > now, event.startTime < until {
                items.append(.init(id: event.id, title: event.title, start: event.startTime, end: event.endTime, hasTime: true, kind: .event))
            }
        }
        for occ in (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [] {
            guard occ.status == .scheduled, let routine = occ.routine, routine.isActive, NotificationPlanner.hasTime(occ) else { continue }
            let end = occ.scheduledDate.addingTimeInterval(TimeInterval(occ.minutes * 60))
            guard end > now, occ.scheduledDate < until else { continue }
            items.append(.init(id: occ.id, title: occ.title, start: occ.scheduledDate, end: end, hasTime: true, kind: .routine))
        }
        for task in (try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? [] {
            guard task.status == .open, let due = task.dueDate, due >= today, due < until, !task.dueTimeIncluded || due > now else { continue }
            items.append(.init(id: task.id, title: task.title, start: due, end: due, hasTime: task.dueTimeIncluded, kind: .task))
        }
        return DayPlan(items: items.sorted { ($0.start, $0.title) < ($1.start, $1.title) }, accentHex: theme.accentHex, backgroundHex: theme.backgroundHex)
    }

    static func makeSnapshot(modelContext: ModelContext, previous: SkySnapshot?, now: Date) -> SkySnapshot {
        let completions = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { $0.status == .completed }
            .map { $0.completedAt ?? $0.scheduledDate }
        let theme = DONNATheme.current
        var sky = SkySnapshot.merged(completions: completions, previous: previous, now: now,
                                     accentHex: theme.accentHex, backgroundHex: theme.backgroundHex)
        let finds = SkyReward.layout(modelContext: modelContext).shown(SkyReward.finds(modelContext: modelContext))
        sky.finds = finds.isEmpty ? nil : finds
        sky.light = SkyReward.state(modelContext: modelContext, now: now).shown
        return sky
    }
}
