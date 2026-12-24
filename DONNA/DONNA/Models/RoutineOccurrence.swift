import Foundation
import SwiftData

@Model class RoutineOccurrence {
    @Attribute(.unique) var id: UUID
    var routine: Routine?
    var scheduledDate: Date
    var status: OccurrenceStatus
    var completedAt: Date?
    var skippedReason: String?
    var dataLayer: DataLayer
    /// Set when an activity counts as this routine for the day („Gym" as „Sport").
    var titleOverride: String?
    var minutesOverride: Int?
    /// How long it really was, if known. Shorter than planned still counts as done.
    var actualMinutes: Int?
    /// Where it takes place this time.
    var place: String?

    var kind: RoutineKind { routine?.kind ?? .build }
    /// „Wenn fällig", from an earlier day.
    /// R1-18: a past day shows only what was done, never a list of what was not. Nothing is
    /// deleted; an open „due“ entry still waits on today (`isOverdue`).
    func isShown(today: Date = Calendar.current.startOfDay(for: Date())) -> Bool {
        status == .completed || scheduledDate >= today || isOverdue
    }
    var isOverdue: Bool { status == .scheduled && kind == .due && scheduledDate < Calendar.current.startOfDay(for: Date()) }
    /// Stands for an appointment, so changes of the routine leave it alone.
    var isCounted: Bool { minutesOverride != nil }
    var title: String { titleOverride ?? routine?.title ?? "Routine" }
    /// Done time: the real one, otherwise the planned one.
    var doneMinutes: Int { actualMinutes ?? minutes }
    var minutes: Int { minutesOverride ?? routine?.durationMinutes ?? 30 }

    init(id: UUID = UUID(), routine: Routine? = nil, scheduledDate: Date, status: OccurrenceStatus = .scheduled, completedAt: Date? = nil, skippedReason: String? = nil, dataLayer: DataLayer = .hot) {
        self.id = id
        self.routine = routine
        self.scheduledDate = scheduledDate
        self.status = status
        self.completedAt = completedAt
        self.skippedReason = skippedReason
        self.dataLayer = dataLayer
    }
}
