import Foundation
import SwiftData

/// Answers "what's coming up" questions locally instead of via Gemini.
///
/// The Gemini context is deliberately anonymised and limited to the next 12 hours, so it
/// cannot describe the user's week — and it should not see titles anyway. These overviews
/// are read-only, built on-device, and never leave the app.
enum OverviewAnswers {

    enum Kind { case today, tomorrow, week }

    /// Detects an overview question. Deliberately narrow: anything that could be a
    /// request to *change* something still goes to Gemini.
    static func detect(_ text: String) -> Kind? {
        let t = text.lowercased()
        let changeWords = ["verschieb", "lösch", "trag", "erstell", "leg ", "anlegen", "ändere", "streich", "absag"]
        guard !changeWords.contains(where: { t.contains($0) }) else { return nil }

        // A week named in passing („irgendwann nächste Woche Steuer") is a task, not a question (R1-01).
        let weekPhrases = ["meine woche", "diese woche", "die woche", "nächste woche", "nächsten woche", "kommende woche", "nächsten tage",
                           "wochenübersicht", "überblick über die woche", "was steht die woche", "woche an"]
        let named = weekPhrases.contains(where: { t.contains($0) })
        if t.contains("wochenübersicht") || (named && isQuestion(t)) { return .week }

        let todayPhrases = ["was steht heute", "was hab ich heute", "was habe ich heute", "mein tag",
                            "heute an?", "tagesübersicht", "was ist heute los"]
        if todayPhrases.contains(where: { t.contains($0) }) { return .today }
        // „was hab ich morgen" (R1-07): Gemini only sees twelve hours without titles.
        if t.firstMatch(of: /\bmorgen\b/) != nil, !t.contains("guten morgen"), isQuestion(t) { return .tomorrow }
        return nil
    }

    /// „was steht nächste woche an", „wie sieht meine woche aus", „zeig mir die woche".
    static func isQuestion(_ text: String) -> Bool {
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if t.firstMatch(of: /^(und\s+)?(was|wie|welche\w*|wann|zeig\w*|gib\s+mir|hab\s+ich|habe\s+ich|steht|stehen|gibt\s+es|ist|bin\s+ich|erzähl\w*|sag\s+mir)\b/) != nil { return true }
        if t.contains("überblick") || t.contains("übersicht") || t.firstMatch(of: /\b(an|los|geplant|ansteht)\s*\?+$/) != nil { return true }
        // „… fängt erst um 23 an" says something (R2-06): „an" at the end asks only with a question word.
        if t.firstMatch(of: /\b(an|los|geplant|ansteht)$/) != nil, t.firstMatch(of: /\b(was|wie|wann|welche\w*|wo|wer)\b/) != nil { return true }
        // Only the phrase itself: „meine woche?"
        return t.replacing(/[?!.\s]+/, with: " ").trimmingCharacters(in: .whitespaces) == "meine woche"
    }

    @MainActor
    static func answer(_ kind: Kind, modelContext: ModelContext, now: Date = Date()) -> String {
        switch kind {
        case .today:
            // In the evening: what was on today, then a look at tomorrow (R1-15).
            if ProactiveMonitor.isEvening(now) {
                let tasks = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []).filter { $0.status == .open }
                let today = DayOverview.sentence(
                    of: now, label: "Heute",
                    events: ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events,
                    occurrences: (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [], tasks: tasks)
                return today + " " + ProactiveMonitor.tomorrowSentence(modelContext: modelContext, referenceDate: now)
            }
            // Same wording as the morning briefing, minus the greeting.
            let text = ProactiveMonitor().buildMorningBriefingText(modelContext: modelContext, referenceDate: now)
            return ["Guten Morgen. ", "Hallo. ", "Guten Abend. "].reduce(text) { $0.replacingOccurrences(of: $1, with: "") }
        case .tomorrow:
            let cal = Calendar.current
            guard let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) else { return "" }
            return DayOverview.sentence(
                of: tomorrow, label: "Morgen",
                events: ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events,
                occurrences: (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [],
                tasks: (try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? [])
        case .week:
            return weekText(modelContext: modelContext, now: now)
        }
    }

    @MainActor
    private static func weekText(modelContext: ModelContext, now: Date) -> String {
        let cal = Calendar.current
        let start = cal.startOfDay(for: now)
        guard let end = cal.date(byAdding: .day, value: 7, to: start) else { return "" }

        let events = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events)
            .sorted { $0.startTime < $1.startTime }
            .filter { event in (0..<7).contains { cal.date(byAdding: .day, value: $0, to: start).map { event.occurs(on: $0) } ?? false } }
        let occurrences = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { DayOverview.isListed($0) && $0.scheduledDate >= now && $0.scheduledDate < end }
        let tasks = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? [])
            .filter { task in
                guard task.status == .open, let due = task.dueDate else { return false }
                return due >= start && due < end
            }

        guard !events.isEmpty || !occurrences.isEmpty || !tasks.isEmpty else {
            return "Die nächsten sieben Tage sind noch frei. Möchtest du etwas planen?"
        }

        var lines: [String] = ["Deine nächsten sieben Tage:"]
        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: start) else { continue }
            let dayEvents = events.filter { $0.occurs(on: day) }
            guard !dayEvents.isEmpty else { continue }
            let label = offset == 0 ? "Heute" : offset == 1 ? "Morgen" : dayFormatter.string(from: day)
            let items = dayEvents.map { event -> String in
                event.isAnnual || event.spansWholeDay
                    ? "\(event.title) (ganztägig)"
                    : "\(event.title) \(timeFormatter.string(from: event.startTime))"
            }
            lines.append("• \(label): \(items.joined(separator: ", "))")
        }
        if !occurrences.isEmpty {
            let titles = Set(occurrences.map(\.title)).sorted()
            lines.append("Routinen: \(occurrences.count)× geplant (\(titles.joined(separator: ", "))).")
        }
        if !tasks.isEmpty {
            lines.append(tasks.count == 1
                ? "Fällig: \(tasks[0].title)."
                : "\(tasks.count) Aufgaben werden fällig.")
        }
        return lines.joined(separator: "\n")
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEE d.M."
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "HH:mm"
        return f
    }()
}
