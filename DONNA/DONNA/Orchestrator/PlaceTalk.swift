import Foundation
import SwiftData

/// „Die Adresse vom Zahnarzt ist Bahnhofstr. 3": adds a place to what is already there. On the
/// device, because an address says more about someone than a time.
@MainActor
enum PlaceTalk {
    static func proposal(in text: String, subject: ChatSubject?, last: ChatSubject?, modelContext: ModelContext, now: Date = Date()) -> (text: String, json: String)? {
        guard !text.hasSuffix("?"),
              let m = text.firstMatch(of: /(?i)\b(?:adresse|anschrift|ort)\b(.*?)(?:\b(?:ist|lautet|wäre)\b:?|:)\s+(.+)$/) else { return nil }
        let place = String(m.2).trimmingCharacters(in: CharacterSet(charactersIn: " .,\n"))
        let about = String(m.1).lowercased()
        guard place.count >= 3 else { return nil }

        func make(_ title: String, _ date: Date, _ key: String, _ id: UUID) -> (text: String, json: String)? {
            guard let data = try? JSONSerialization.data(withJSONObject: ["type": "setPlace", key: id.uuidString, "place": place], options: [.sortedKeys]) else { return nil }
            return ("Ort für „\(title)“ am \(DayWords.label(date)): \(place). Eintragen?", String(decoding: data, as: UTF8.self))
        }
        let events = ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>(sortBy: [SortDescriptor(\.startTime)]))) ?? []).filter { $0.isAnnual || $0.endTime > now }
        if let subject, subject.kind == .event {
            return events.first { $0.id == subject.id }.flatMap { make($0.title, $0.startTime, "eventID", $0.id) }
        }
        let named = events.map { (event: $0, score: EntryTalk.match(title: $0.title, in: about)) }.filter { $0.score > 0 }
        if let best = named.max(by: { ($0.score, $1.event.startTime) < ($1.score, $0.event.startTime) })?.event { return make(best.title, best.startTime, "eventID", best.id) }
        let occurrences = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>(sortBy: [SortDescriptor(\.scheduledDate)]))) ?? [])
            .filter { $0.status == .scheduled && $0.scheduledDate >= Calendar.current.startOfDay(for: now) }
        if let occ = occurrences.first(where: { EntryTalk.match(title: $0.title, in: about) > 0 }) { return make(occ.title, occ.scheduledDate, "occurrenceID", occ.id) }
        // „Die Adresse ist …" right after something was entered.
        let isBare = about.components(separatedBy: CharacterSet.letters.inverted).allSatisfy { ["", "davon", "dafür", "dazu", "dort"].contains($0) }
        guard isBare, let last, let event = events.first(where: { $0.id == last.id }) else { return nil }
        return make(event.title, event.startTime, "eventID", event.id)
    }
}
