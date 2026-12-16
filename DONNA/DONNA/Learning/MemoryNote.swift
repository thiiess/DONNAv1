import Foundation
import SwiftData

/// One thing DONNA remembers (B5): from a weekly check-in after the user said yes, or because
/// the user told her to („Merk dir, dass …"). Always visible and deletable under „Was DONNA weiß", never sent to Gemini.
/// Stored as JSON in a `Preference` with the prefix below, so undo and delete already work.
struct MemoryNote: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case helped, routine, fact }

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
        return ["was hast du dir gemerkt", "was merkst du dir", "woran erinnerst du dich", "was weißt du über", "was weisst du über"].contains { t.contains($0) }
    }

    /// „Merk dir, dass Lea keinen Koriander mag" → „Lea keinen Koriander mag". Not „merk dir den Termin morgen um 10".
    static func fact(in text: String) -> String? {
        guard let m = text.firstMatch(of: /(?i)^\s*(?:bitte\s+)?(?:merke?|notiere?)\s+dir\s*(?:bitte\s*)?(?:[:,]\s*(?:dass\s+)?|dass\s+)(.+)$/) else { return nil }
        let fact = String(m.1).trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
        return fact.count >= 3 && fact.count <= 300 ? fact : nil
    }

    @MainActor
    static func answer(to question: String, in context: ModelContext) -> String {
        let t = question.lowercased()
        guard let r = t.range(of: "was weißt du über ") ?? t.range(of: "was weisst du über ") else { return answer(in: context) }
        let name = t[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " ?.!"))
        if ["mich", "mich?"].contains(name) { return answer(in: context) }
        let found = all(in: context).filter { $0.text.lowercased().contains(name) }
        guard !found.isEmpty else { return "Dazu habe ich mir nichts gemerkt." }
        return found.prefix(6).map { "• \($0.text)" }.joined(separator: "\n")
    }

    @MainActor
    static func answer(in context: ModelContext) -> String {
        let notes = all(in: context)
        guard !notes.isEmpty else {
            return "Ich habe mir noch nichts gemerkt. Schreib zum Beispiel „Merk dir, dass Lea keinen Koriander mag“."
        }
        return "Das habe ich mir gemerkt:\n" + notes.prefix(6).map { "• \($0.text)" }.joined(separator: "\n")
            + "\nAlles ansehen und löschen kannst du in den Einstellungen unter „Was DONNA weiß“."
    }
}
