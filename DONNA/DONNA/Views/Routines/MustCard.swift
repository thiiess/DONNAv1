import SwiftUI

/// What has to be done today and whose time has come, in one list. One tap each, or one for all.
struct MustCard: View {
    let items: [RoutineOccurrence]
    let run: (DONNACommand) -> Void

    /// Open ones of today, from their time on.
    @MainActor
    static func items(in occurrences: [RoutineOccurrence], now: Date) -> [RoutineOccurrence] {
        occurrences.filter {
            $0.status == .scheduled && $0.routine?.isActive == true && $0.kind == .must && NotificationPlanner.hasTime($0)
                && Calendar.current.isDate($0.scheduledDate, inSameDayAs: now) && $0.scheduledDate <= now
        }.sorted { ($0.scheduledDate, $0.title) < ($1.scheduledDate, $1.title) }
    }

    /// What the card at the top shows right now: nothing while the look back at the evening is open.
    /// The list below leaves these out (R2-22).
    @MainActor
    static func shown(in occurrences: [RoutineOccurrence], closedOn: String, focus: UUID?, now: Date) -> [RoutineOccurrence] {
        if focus == nil, EveningRecap.current(in: occurrences, closedOn: closedOn, settings: NotificationSettings(defaults: .standard), now: now) != nil { return [] }
        return items(in: occurrences, now: now)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DonnaSectionHeader("Noch offen für heute")
            ForEach(items) { occ in
                HStack(spacing: 2) {
                    CheckCircle(isDone: false, color: DS.Colors.warmAccent, label: occ.title) { run(.completeOccurrence(id: occ.id)) }
                    Text(occ.title).foregroundStyle(DS.Colors.textPrimary)
                    Spacer()
                    Text(FlexibleTime.clock(occ.scheduledDate)).font(.caption.monospacedDigit()).foregroundStyle(DS.Colors.textTertiary)
                }
                .padding(.leading, -10)
            }
            if items.count > 1 {
                Button("Alle erledigt") { run(.completeOccurrences(ids: items.map(\.id))) }.buttonStyle(.donna)
            }
        }
    }
}
