import Foundation

/// One learning block of the day with the breaks really taken. The 90 minutes count from the
/// last break, not from the plan: whoever stops at 16:00 is not reminded at 16:30.
struct LearnSession: Codable, Equatable, Identifiable {
    struct Pause: Codable, Equatable { var start: Date; var end: Date? }

    static let focus: TimeInterval = 90 * 60
    static let pauseLength: TimeInterval = 15 * 60
    /// Right before the end a break is not worth it.
    private static let tail: TimeInterval = 10 * 60

    /// Event or routine entry.
    var id: UUID
    var title: String
    var start: Date
    var end: Date
    var accentHex = "#E8A06A"
    var pauses: [Pause] = []
    /// „In 15 Minuten"
    var snoozedUntil: Date?
    /// When a running break is meant to be over.
    var pauseUntil: Date?
    /// „Ohne Pausen-Tipp": no lines, no reminders; pausing by hand still works.
    var isQuiet = false
    /// „Fertig für heute", before the planned end.
    var finishedAt: Date?

    var isPaused: Bool { pauses.last.map { $0.end == nil } == true }
    func isRunning(at now: Date) -> Bool { finishedAt == nil && now >= start && now < end }
    /// Start of the block, or the end of the last break.
    var focusStart: Date { pauses.last?.end ?? start }

    /// Suggested from here on, as if each one is taken. Empty during a break.
    var breaks: [Date] {
        guard !isPaused, !isQuiet, finishedAt == nil else { return [] }
        var result: [Date] = []
        var next = focusStart.addingTimeInterval(Self.focus)
        if let snoozedUntil, snoozedUntil > next { next = snoozedUntil }
        while next < end.addingTimeInterval(-Self.tail) {
            result.append(next)
            next = next.addingTimeInterval(Self.pauseLength + Self.focus)
        }
        return result
    }

    /// Minutes of learning without the breaks.
    func focusMinutes(until now: Date) -> Int {
        let total = max(0, min(now, end).timeIntervalSince(start))
        let rest = pauses.reduce(0) { $0 + max(0, min($1.end ?? now, end).timeIntervalSince($1.start)) }
        return Int(max(0, total - rest) / 60)
    }

    enum Change: Equatable { case pause, resume, later, longer, finish, quiet(Bool) }

    mutating func apply(_ change: Change, at now: Date) {
        switch change {
        case .pause:
            guard !isPaused, isRunning(at: now) else { return }
            pauses.append(Pause(start: now))
            pauseUntil = now.addingTimeInterval(Self.pauseLength)
            snoozedUntil = nil
        case .resume:
            guard isPaused else { return }
            pauses[pauses.count - 1].end = now
            pauseUntil = nil
        case .later:  if !isPaused { snoozedUntil = now.addingTimeInterval(15 * 60) }
        case .longer: if isPaused { pauseUntil = max(now, pauseUntil ?? now).addingTimeInterval(10 * 60) }
        case .finish:
            guard isRunning(at: now) else { return }
            if isPaused { pauses[pauses.count - 1].end = now }
            pauseUntil = nil
            finishedAt = now
        case .quiet(let value): isQuiet = value
        }
    }
}

/// Kept in the app group, so a button on the lock screen works while DONNA is closed.
enum LearnStore {
    /// Set in tests and demo mode: nothing is written.
    nonisolated(unsafe) static var memory: [LearnSession]?
    static let changed = Notification.Name("donna_learn_changed")
    private static var fileURL: URL? { SkySnapshot.fileURL?.deletingLastPathComponent().appending(path: "learn.json") }

    static func load() -> [LearnSession] {
        if let memory { return memory }
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([LearnSession].self, from: data)) ?? []
    }

    static func save(_ sessions: [LearnSession]) {
        if memory != nil { memory = sessions } else if let url = fileURL { try? JSONEncoder().encode(sessions).write(to: url, options: .atomic) }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// The plan decides which blocks exist and when; breaks already taken stay.
    static func merged(_ blocks: [LearnSession], into old: [LearnSession]) -> [LearnSession] {
        blocks.map { block in
            guard var kept = old.first(where: { $0.id == block.id }) else { return block }
            // On another day it is a fresh start.
            if !Calendar.current.isDate(kept.start, inSameDayAs: block.start) { return block }
            kept.title = block.title
            kept.start = block.start
            kept.end = block.end
            kept.accentHex = block.accentHex
            return kept
        }
    }
}
