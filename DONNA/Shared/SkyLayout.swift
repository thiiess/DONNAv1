import Foundation

/// Which finds stand in the sky of the week, chosen by the user. Few on purpose: the middle
/// belongs to the stars of the routines. Everything else is in the collection.
struct SkyLayout: Codable, Equatable {
    enum Place: String, Codable, CaseIterable {
        case left, middle, right, hillOne, hillTwo, back

        var title: String {
            switch self {
            case .left: "Links"
            case .middle: "Mitte"
            case .right: "Rechts"
            case .hillOne, .hillTwo: "Hügel"
            case .back: "Hintergrund"
            }
        }
        /// Above the stars of the week and beside the moon.
        var point: (x: Double, y: Double) {
            switch self {
            case .left: (0.13, 0.15)
            case .middle: (0.39, 0.12)
            case .right: (0.64, 0.16)
            default: (0.5, 0.42)
            }
        }
    }

    /// Place → `SkyFind.week`
    var weeks: [String: String] = [:]

    static func places(for kind: SkyFind.Kind) -> [Place] {
        kind.isBackdrop ? [.back] : kind.ground != nil ? [.hillOne, .hillTwo] : [.left, .middle, .right]
    }

    func place(of find: SkyFind) -> Place? { weeks.first { $0.value == find.week }.flatMap { Place(rawValue: $0.key) } }
    func find(at place: Place, in finds: [SkyFind]) -> SkyFind? { weeks[place.rawValue].flatMap { week in finds.first { $0.week == week } } }

    mutating func remove(_ find: SkyFind) { weeks = weeks.filter { $0.value != find.week } }
    /// Two that both stand in the sky change places; otherwise the one there steps down.
    mutating func set(_ find: SkyFind, at place: Place) {
        let before = self.place(of: find), there = weeks[place.rawValue]
        remove(find)
        weeks[place.rawValue] = find.week
        if let before, let there, before != place { weeks[before.rawValue] = there }
    }

    /// A free place, otherwise the one with the oldest find.
    func suggestion(for find: SkyFind, finds: [SkyFind]) -> Place {
        let places = Self.places(for: find.kind)
        if let own = place(of: find) { return own }
        if let free = places.first(where: { self.find(at: $0, in: finds) == nil }) { return free }
        return places.min { (weeks[$0.rawValue] ?? "").compare(weeks[$1.rawValue] ?? "", options: .numeric) == .orderedAscending } ?? places[0]
    }

    /// Before anything was chosen: the newest ones.
    static func automatic(_ finds: [SkyFind]) -> SkyLayout {
        var layout = SkyLayout()
        for find in finds { layout.set(find, at: layout.suggestion(for: find, finds: finds)) }
        return layout
    }

    /// The finds to draw, each with its place.
    func shown(_ finds: [SkyFind]) -> [SkyFind] {
        Place.allCases.compactMap { place in
            guard var find = find(at: place, in: finds), Self.places(for: find.kind).contains(place) else { return nil }
            find.place = place
            return find
        }
    }
}
