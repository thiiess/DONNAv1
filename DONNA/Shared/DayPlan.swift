import Foundation

/// What the day widget shows (V2-S9): the next entries with their titles. A file of its own,
/// because the sky widget's file must never hold titles. Stays inside the app group.
struct DayPlan: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        enum Kind: String, Codable { case event, routine, task }
        var id: UUID
        var title: String
        /// Start of the day for entries without a time.
        var start: Date
        var end: Date
        var hasTime: Bool
        var kind: Kind
    }

    var items: [Item] = []
    var accentHex = "#E8A06A"
    var backgroundHex = "#16120F"

    static var fileURL: URL? { SkySnapshot.fileURL?.deletingLastPathComponent().appending(path: "day.json") }

    static func load(from url: URL? = fileURL) -> DayPlan? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DayPlan.self, from: data)
    }
    func save(to url: URL? = fileURL) throws {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    // MARK: Reading

    /// Still ahead or going on, with a time, in order.
    func upcoming(at date: Date) -> [Item] { items.filter { $0.hasTime && $0.end > date }.sorted { $0.start < $1.start } }

    func upcoming(on day: Date, at date: Date) -> [Item] {
        upcoming(at: date).filter { Calendar.current.isDate($0.start, inSameDayAs: day) || ($0.start < day && Calendar.current.isDate(day, inSameDayAs: date)) }
    }
    func untimed(on day: Date) -> [Item] { items.filter { !$0.hasTime && Calendar.current.isDate($0.start, inSameDayAs: day) } }

    /// When the picture changes by itself.
    func changes(after date: Date) -> [Date] {
        let cal = Calendar.current
        let limit = date.addingTimeInterval(48 * 3600)
        let midnights = (1...2).compactMap { cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: date)) }
        return Array(Set(items.filter(\.hasTime).flatMap { [$0.start, $0.end] } + midnights).filter { $0 > date && $0 < limit }.sorted().prefix(40))
    }

    static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
