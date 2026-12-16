import Foundation

/// What the app hands to the widget (B3). Deliberately no routine titles: the widget can
/// sit on the lock screen. Only when something was completed, plus the theme colours.
struct SkySnapshot: Codable, Equatable {
    /// Completions of the last 14 days, oldest first.
    var recent: [Date] = []
    /// Everything completed before that. Never goes down (see `merged`).
    var older: Int = 0
    var accentHex = "#E8A06A"
    var backgroundHex = "#16120F"
    /// What stays in the sky; nil in files from before.
    var finds: [SkyFind]?
    /// 0…1: how far the light for the next find has grown.
    var light: Double?

    static let retainedDays = 14

    // MARK: Shared file

    /// On the Mac the group starts with the team ID and needs no provisioning profile; iOS
    /// requires the „group." form. Keep in sync with the entitlements files.
    static var appGroup: String {
        #if os(macOS)
        "TP4RP5VG9T.com.thieskleber.donna"
        #else
        "group.com.thieskleber.donna"
        #endif
    }

    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: "sky.json")
    }

    static func load(from url: URL? = fileURL) -> SkySnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SkySnapshot.self, from: data)
    }

    func save(to url: URL? = fileURL) throws {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    // MARK: Building

    /// Distant stars never disappear: deleting a routine or archiving old data must not
    /// take away what was already done. Recent ones may go, so undo still works.
    static func merged(completions: [Date], previous: SkySnapshot?, now: Date,
                       accentHex: String, backgroundHex: String) -> SkySnapshot {
        let cutoff = Calendar.current.date(byAdding: .day, value: -retainedDays, to: Calendar.current.startOfDay(for: now)) ?? now
        let aged = previous?.recent.filter { $0 < cutoff }.count ?? 0
        return SkySnapshot(
            recent: completions.filter { $0 >= cutoff && $0 <= now }.sorted(),
            older: max(completions.filter { $0 < cutoff }.count, (previous?.older ?? 0) + aged),
            accentHex: accentHex,
            backgroundHex: backgroundHex
        )
    }
}

// MARK: - Sky

/// The stars for one moment. Positions are derived from the completion time, so a star
/// stays where it is between redraws.
struct Sky: Equatable {
    struct Star: Equatable {
        var x: Double
        var y: Double
        var size: Double
        /// 0 = six days ago … 6 = today; nil = distant star.
        var day: Int?
        /// Decides shape and colour.
        var seed: UInt64 = 0
        /// The first star of each day carries the constellation line.
        var isAnchor = false
        /// The first one after a few quiet days comes in as a shooting star.
        var isReturn = false
    }

    static let maxDistant = 120
    static let weekTop = 0.29
    static let weekHeight = 0.36

    /// Distance to the nearest neighbour; the column is much taller than wide.
    private static func clearance(_ p: (u: Double, v: Double), _ others: [(u: Double, v: Double)]) -> Double {
        others.map { abs($0.v - p.v) + 0.2 * abs($0.u - p.u) }.min() ?? 1
    }

    static func seed(_ moment: Date) -> UInt64 { UInt64(bitPattern: Int64(moment.timeIntervalSince1970)) }

    var week: [Star]
    var distant: [Star]
    var finds: [SkyFind] = []
    /// 0…1: a faint band that grows with everything ever done.
    var milkyWay = 0.0
    var light = 0.0

    init(snapshot: SkySnapshot, at date: Date) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: date)
        var placed: [Int: [(u: Double, v: Double)]] = [:]
        var week: [Star] = []
        var aged = snapshot.older
        var previous: Date?
        for moment in snapshot.recent where moment <= date {
            let pause = previous.map { cal.dateComponents([.day], from: cal.startOfDay(for: $0), to: cal.startOfDay(for: moment)).day ?? 0 } ?? 0
            previous = moment
            let ago = cal.dateComponents([.day], from: cal.startOfDay(for: moment), to: today).day ?? 0
            guard ago < 7 else { aged += 1; continue }
            let day = 6 - ago
            var random = SeededRandom(seed: Self.seed(moment))
            let size = 0.75 + 0.5 * random.next()
            // Stars of one day share a narrow column: of a few candidates, take the one
            // farthest from those already there.
            let neighbours = placed[day] ?? []
            var spot = (u: random.next(), v: random.next())
            if !neighbours.isEmpty {
                for _ in 0..<7 {
                    let candidate = (u: random.next(), v: random.next())
                    if Self.clearance(candidate, neighbours) > Self.clearance(spot, neighbours) { spot = candidate }
                }
            }
            placed[day, default: []].append(spot)
            week.append(Star(
                x: 0.08 + (Double(day) + 0.2 + 0.6 * spot.u) / 7 * 0.84,
                y: Self.weekTop + Self.weekHeight * spot.v,
                size: size,
                day: day,
                seed: Self.seed(moment),
                isAnchor: neighbours.isEmpty,
                isReturn: pause > 3
            ))
        }
        self.week = week
        distant = (0..<min(aged, Self.maxDistant)).map { index in
            var random = SeededRandom(seed: UInt64(index) &* 7919 &+ 17)
            return Star(x: random.next(), y: 0.04 + 0.70 * random.next(), size: 0.3 + 0.7 * random.next(), seed: UInt64(index))
        }
        finds = snapshot.finds ?? []
        light = min(1, max(0, snapshot.light ?? 0))
        milkyWay = aged < 30 ? 0 : min(1, Double(aged) / 300)
    }

    var accessibilityText: String {
        switch week.count {
        case 0:  return "Sternenhimmel. Diese Woche ist noch Platz für Sterne."
        case 1:  return "Sternenhimmel. Ein Stern aus den letzten sieben Tagen."
        default: return "Sternenhimmel. \(week.count) Sterne aus den letzten sieben Tagen."
        }
    }
}

/// SplitMix64: same seed, same sky — `Double.random` would reshuffle on every redraw.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
}
