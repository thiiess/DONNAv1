import Foundation

/// What a week asks of each routine: the own plan minus a reserve. Every routine counts the
/// same, so seven glasses of water do not stand in for learning. Pure, so it can be tested.
@MainActor
struct WeekGoal: Identifiable {
    let id: UUID
    let title: String
    let done: Int
    let target: Int
    /// Set where the stars stand for days but every single time counts („Muss sein“).
    var exact: Double?
    var share: Double { exact ?? (target == 0 ? 1 : min(1, Double(done) / Double(target))) }

    private static let mustID = UUID(uuidString: "00000000-0000-0000-0000-00000000DA17")!

    /// Once or twice: all of them. Three to five: one may be missing. From six on: two, or two
    /// days' worth if it is planned several times a day.
    static func target(planned: Int) -> Int { planned <= 2 ? planned : planned <= 5 ? planned - 1 : planned <= 7 ? planned - 2 : planned - planned * 2 / 7 }

    /// `restDays` („2026-12-16"): recovery days ask for nothing, but what was done counts.
    /// `section`: only completions from `from` (inclusive) until `to` (exclusive) count as done,
    /// by `completedAt`; nil ends are open. Targets always come from the whole week.
    static func goals(in occurrences: [RoutineOccurrence], week: DateInterval, restDays: Set<String> = [], section: (from: Date?, to: Date?) = (nil, nil)) -> [WeekGoal] {
        let inWeek = occurrences.filter { occ in
            guard let routine = occ.routine, occ.scheduledDate >= week.start, occ.scheduledDate < week.end else { return false }
            return occ.status == .completed || (routine.isActive && (routine.kind == .must || !restDays.contains(DateFormatter.isoDate.string(from: occ.scheduledDate))))
        }
        func counts(_ occ: RoutineOccurrence) -> Bool {
            guard occ.status == .completed else { return false }
            let moment = occ.completedAt ?? occ.scheduledDate
            return section.from.map { moment >= $0 } ?? true && section.to.map { moment < $0 } ?? true
        }
        // „Wenn fällig“ gives stars but asks for nothing.
        let goals = Dictionary(grouping: inWeek.filter { $0.kind == .build }) { $0.routine!.id }.map { id, group in
            WeekGoal(id: id, title: group[0].routine!.title, done: group.filter(counts).count, target: target(planned: group.count), exact: nil)
        }.sorted { ($0.title, $0.id.uuidString) < ($1.title, $1.id.uuidString) }
        // All of it together is one: two tablets must not weigh more than learning.
        let must = inWeek.filter { $0.kind == .must }
        guard !must.isEmpty else { return goals }
        let days = Dictionary(grouping: must) { Calendar.current.startOfDay(for: $0.scheduledDate) }
        // A day belongs to the section in which its last one was done.
        let doneDays = days.values.filter { day in
            day.allSatisfy { $0.status == .completed } && day.max { ($0.completedAt ?? $0.scheduledDate) < ($1.completedAt ?? $1.scheduledDate) }.map(counts) == true
        }
        return goals + [WeekGoal(id: mustID, title: "Was sein muss", done: doneDays.count, target: days.count,
                                 exact: Double(must.filter(counts).count) / Double(must.count))]
    }

    /// nil without routines: such a week is neither good nor bad.
    static func share(_ goals: [WeekGoal]) -> Double? {
        goals.isEmpty ? nil : goals.reduce(0) { $0 + $1.share } / Double(goals.count)
    }

    /// „45 Minuten", „1 Stunde", „2,5 Stunden", „9 Stunden"
    static func length(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) Minuten" }
        let half = Int((Double(minutes) / 30).rounded())
        if half == 2 { return "1 Stunde" }
        return half.isMultiple(of: 2) ? "\(half / 2) Stunden" : "\(half / 2),5 Stunden"
    }
}
