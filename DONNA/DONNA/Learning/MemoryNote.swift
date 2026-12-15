import Foundation
import SwiftData

/// One thing DONNA remembers from a weekly check-in (B5). Saved only after the user said
/// yes, visible and deletable under „Was DONNA weiß", never sent to Gemini.
/// Stored as JSON in a `Preference` with the prefix below, so undo and delete already work.
struct MemoryNote: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case helped, routine }

    var id = UUID()
    var date = Date()
    var kind: Kind
    /// The user's own words: what helped, or what got in the way.
    var answer: String
    /// Full sentence for the list and the recap.
    var text: String
    var routineID: UUID? = nil
    /// True if the check-in changed this routine.
    var changed = false
    /// Suggestion the user turned down; not offered again for a while.
    var declined: String? = nil

    static let keyPrefix = "memory_"
    static let limit = 40
    var key: String { Self.keyPrefix + id.uuidString }

    init(kind: Kind, answer: String, text: String, date: Date = Date(), routineID: UUID? = nil, changed: Bool = false, declined: String? = nil) {
        self.kind = kind
        self.answer = answer
        self.text = text
        self.date = date
        self.routineID = routineID
        self.changed = changed
        self.declined = declined
    }

    init?(_ preference: Preference) {
        guard preference.key.hasPrefix(Self.keyPrefix),
              let note = try? JSONDecoder().decode(MemoryNote.self, from: Data(preference.value.utf8)) else { return nil }
        self = note
    }

    /// Newest first.
    @MainActor
    static func all(in context: ModelContext) -> [MemoryNote] {
        ((try? context.fetch(FetchDescriptor<Preference>())) ?? [])
            .compactMap(MemoryNote.init)
            .sorted { $0.date > $1.date }
    }

    // MARK: „Was hast du dir gemerkt?"

    static func isQuestion(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["was hast du dir gemerkt", "was merkst du dir", "woran erinnerst du dich"].contains { t.contains($0) }
    }

    @MainActor
    static func answer(in context: ModelContext) -> String {
        let notes = all(in: context)
        guard !notes.isEmpty else {
            return "Ich habe mir noch nichts gemerkt. Nach einem Wochen-Check-in frage ich dich, ob ich mir etwas merken soll."
        }
        return "Das habe ich mir gemerkt:\n" + notes.prefix(6).map { "• \($0.text)" }.joined(separator: "\n")
            + "\nAlles ansehen und löschen kannst du in den Einstellungen unter „Was DONNA über mich weiß“."
    }
}
