import Foundation
import Observation
import SwiftData

/// The learning blocks of today and the next two days, as the views see them.
@MainActor
@Observable
final class LearnBoard {
    static let shared = LearnBoard()
    static let minimumMinutes = 60

    private(set) var sessions: [LearnSession] = []
    @ObservationIgnored private var observer: NSObjectProtocol?

    private init() {
        if TestEnvironment.isIsolated {
            LearnStore.memory = []
            LearnControl.isSilent = true
        }
        // A button on the lock screen changes the file, not this object.
        observer = NotificationCenter.default.addObserver(forName: LearnStore.changed, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LearnBoard.shared.sessions = LearnStore.load() }
        }
        sessions = LearnStore.load()
    }

    func session(_ id: UUID) -> LearnSession? { sessions.first { $0.id == id } }
    func running(at now: Date) -> LearnSession? { sessions.first { $0.isRunning(at: now) } }

    func apply(_ change: LearnSession.Change, to id: UUID) {
        Swift.Task { await LearnControl.apply(change, to: id) }
    }

    /// After every data change and on start: the plan decides, breaks already taken stay.
    func sync(modelContext: ModelContext, now: Date = Date()) {
        let wanted = HintKind.learning.isWanted(modelContext: modelContext)
        let merged = LearnStore.merged(wanted ? Self.blocks(modelContext: modelContext, now: now) : [], into: LearnStore.load())
        LearnStore.save(merged)
        sessions = merged
        Swift.Task { await LearnControl.announce(merged, now: now) }
    }

    static func blocks(modelContext: ModelContext, now: Date) -> [LearnSession] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        guard let until = cal.date(byAdding: .day, value: 3, to: today) else { return [] }
        let accent = DONNATheme.current.accentHex
        let events = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events)
            .filter { !$0.isAnnual && !$0.spansWholeDay && DayAdvisor.category(of: $0) == .learning }
            .map { LearnSession(id: $0.id, title: $0.title, start: $0.startTime, end: $0.endTime, accentHex: accent) }
        let routines = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).compactMap { occ -> LearnSession? in
            guard let routine = occ.routine, routine.isActive, occ.status == .scheduled, NotificationPlanner.hasTime(occ),
                  (routine.category == .custom ? DayAdvisor.category(of: occ.title) : routine.category) == .learning else { return nil }
            return LearnSession(id: occ.id, title: occ.title, start: occ.scheduledDate, end: occ.scheduledDate.addingTimeInterval(TimeInterval(occ.minutes * 60)), accentHex: accent)
        }
        return (events + routines).filter { $0.start >= today && $0.start < until && $0.end.timeIntervalSince($0.start) >= TimeInterval(minimumMinutes * 60) }
            .sorted { $0.start < $1.start }
    }
}
