import Foundation
import SwiftData
import WidgetKit

/// Keeps the sky widget in step with the data. Runs at the same points as
/// `NotificationScheduler.rescheduleAll`: after data commands, undo and on app start.
@MainActor
enum WidgetBridge {

    static func refresh(modelContext: ModelContext, now: Date = Date()) {
        guard !TestEnvironment.isRunningTests else { return }
        let previous = SkySnapshot.load()
        let snapshot = makeSnapshot(modelContext: modelContext, previous: previous, now: now)
        #if DEBUG
        print("[DEBUG] WidgetBridge: stored \(previous?.recent.count ?? -1)+\(previous?.older ?? -1) stars, now \(snapshot.recent.count)+\(snapshot.older)")
        #endif
        guard snapshot != previous else { return }
        do {
            try snapshot.save()
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            #if DEBUG
            print("[DEBUG] WidgetBridge: could not write the sky — \(error)")
            #endif
        }
    }

    static func makeSnapshot(modelContext: ModelContext, previous: SkySnapshot?, now: Date) -> SkySnapshot {
        let completions = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { $0.status == .completed }
            .map { $0.completedAt ?? $0.scheduledDate }
        let theme = DONNATheme.current
        return .merged(completions: completions, previous: previous, now: now,
                       accentHex: theme.accentHex, backgroundHex: theme.backgroundHex)
    }
}
