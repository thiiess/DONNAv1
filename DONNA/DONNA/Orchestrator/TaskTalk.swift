import Foundation

/// „irgendwann nächste woche steuer", „aufgabe steuer nächste woche": a task for a whole week,
/// read on the device (R1-01). It becomes the same time window the task editor offers
/// („Nächste Woche" / „Diese Woche", `TaskWindow`). Anything with a day, a time or a rhythm
/// is not a week task and is left to the other readers.
enum TaskTalk {
    enum Reading: Equatable {
        /// A task proposal: the card's text and its JSON.
        case task(text: String, json: String)
        /// Only „nächste Woche": DONNA asks what about it.
        case askWhat(week: String)
    }

    private enum Week: String { case thisWeek, nextWeek }

    static func read(_ text: String, now: Date = .now) -> Reading? {
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard let (week, phrase) = week(in: t) else { return nil }
        // A question about the week is an overview, a rhythm is a routine, a day or a time an appointment.
        guard !OverviewAnswers.isQuestion(t), !DayWords.isRecurring(t), DayWords.hits(in: t, now: now).isEmpty,
              t.firstMatch(of: /\d{1,2}\s*(uhr|:\d{2}|\.\d{2})|\b\d{1,2}\s*(-|–|bis)\s*\d{1,2}\b|\bum\s+\d|\bhalb\s|\bviertel\b/) == nil,
              t.firstMatch(of: /verschieb|verleg|lösch|absag|streich|erledigt|fertig|abhak|rückgängig|doch nicht/) == nil else { return nil }

        let words = t.replacingOccurrences(of: phrase, with: " ")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" })
            .map(String.init)
        // Sentences about oneself („nächste woche bin ich krank") are not a thing to do.
        let aboutOneself: Set<String> = ["bin", "ist", "sind", "war", "habe", "hab", "hat", "haben", "wir", "er", "sie", "du", "es", "kann", "keine", "kein", "nicht", "frei", "urlaub", "zeit", "wetter"]
        guard !words.contains(where: aboutOneself.contains) else { return nil }
        var rest = Array(words.drop { leading.contains($0) })
        while let last = rest.last, trailing.contains(last) { rest.removeLast() }
        guard !rest.isEmpty else {
            return words.allSatisfy { leading.contains($0) } ? .askWhat(week: phrase) : nil
        }
        guard rest.count <= 6 else { return nil }
        let title = rest.joined(separator: " ").prefix(1).uppercased() + rest.joined(separator: " ").dropFirst()

        let window = week == .nextWeek ? TaskWindow.nextWeek(from: now) : TaskWindow.thisWeek(from: now)
        let json: [String: Any] = ["type": "createTask", "title": title, "within": week.rawValue,
                                   "dueDate": DateFormatter.isoDate.string(from: window.end), "priority": "none"]
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]) else { return nil }
        let out = String(decoding: data, as: UTF8.self)
        return .task(text: ProposalDraft(json: out)?.summary ?? title, json: out)
    }

    /// Filler before the title: „irgendwann", „aufgabe", „ich muss noch die".
    private static let leading: Set<String> = [
        "irgendwann", "aufgabe", "neue", "ich", "muss", "müsste", "sollte", "will", "möchte", "noch", "mal", "bitte",
        "erinner", "erinnere", "mich", "an", "dran", "denken", "trag", "ein", "in", "im", "der", "die", "den", "das", "dem",
        "eine", "einen", "zu", "als", "und", "dass", "da", "dann", "so", "laufe", "bis", "ende", "spätestens",
    ]
    private static let trailing: Set<String> = ["noch", "mal", "bitte", "eintragen", "erledigen", "ein", "an"]

    private static func week(in t: String) -> (Week, String)? {
        if let m = t.firstMatch(of: /(in\s+der\s+|im\s+laufe\s+der\s+)?(nächste[n]?|kommende[n]?)\s+woche/) { return (.nextWeek, String(m.output.0)) }
        if let m = t.firstMatch(of: /(in\s+|im\s+laufe\s+)?(diese[rn]?)\s+woche|(bis\s+)?(zum\s+)?ende\s+der\s+woche|im\s+laufe\s+der\s+woche/) { return (.thisWeek, String(m.output.0)) }
        return nil
    }
}
