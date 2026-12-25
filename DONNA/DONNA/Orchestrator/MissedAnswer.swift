import Foundation
import SwiftData

/// „was hab ich verpasst?" after a few days away: answered on the device (run 3, R3-17).
/// Gemini only sees twelve hours and once said „keine offenen Aufgaben" while one was open.
/// Calm, no numbers, nothing about missed routines, one suggestion.
@MainActor
enum MissedAnswer {

    static func isQuestion(_ text: String) -> Bool {
        let t = text.lowercased()
        guard t.firstMatch(of: /\b(lösch\w*|verschieb\w*|trag\w*|leg\w*|erinner\w*|nicht)\b/) == nil else { return false }
        return t.firstMatch(of: /\bwas\s+(hab|habe)\s+ich\s+(\w+\s+){0,4}?(verpasst|vergessen)\b/) != nil
            || t.firstMatch(of: /\b(hab|habe)\s+ich\s+(irgend)?(et)?was\s+(wichtiges\s+)?(verpasst|vergessen)\b/) != nil
            || t.firstMatch(of: /\bwas\s+ist\s+(alles\s+|so\s+)?(liegen\s*geblieben|liegengeblieben|noch\s+offen)\b/) != nil
    }

    struct Reply {
        let text: String
        let quickReplies: [String]
    }

    static func answer(modelContext: ModelContext, now: Date = Date()) -> Reply {
        let cal = Calendar.current
        let endOfToday = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now
        let open = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? [])
            .filter { $0.status == .open && ($0.dueDate.map { $0 < endOfToday } ?? false) }
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
        var parts: [String] = []
        switch open.count {
        case 0: parts.append("Du hast nichts verpasst, was jetzt drängt.")
        case 1: parts.append("Offen ist noch „\(open[0].title)“.")
        case 2: parts.append("Offen sind noch „\(open[0].title)“ und „\(open[1].title)“.")
        default: parts.append("Offen sind noch „\(open[0].title)“, „\(open[1].title)“ und ein paar Kleinigkeiten.")
        }
        if let next = nextThing(modelContext: modelContext, now: now) {
            parts.append("Heute steht noch „\(next.title)“ um \(next.clock) an.")
        }
        if let first = open.first {
            parts.append("Mein Vorschlag: Fang mit „\(first.title)“ an, der Rest kann warten.")
            return Reply(text: parts.joined(separator: " "), quickReplies: ["\(first.title) auf heute legen"])
        }
        parts.append(parts.count > 1 ? "Mein Vorschlag: Einfach von hier aus weitermachen." : "Mein Vorschlag: Heute ruhig angehen.")
        return Reply(text: parts.joined(separator: " "), quickReplies: [])
    }

    /// The next appointment or routine with a time that is still ahead today.
    static func nextThing(modelContext: ModelContext, now: Date) -> (title: String, clock: String)? {
        let cal = Calendar.current
        let events = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events)
            .filter { !$0.spansWholeDay && $0.startTime > now && cal.isDate($0.startTime, inSameDayAs: now) }
            .map { ($0.title, $0.startTime) }
        let routines = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { $0.status == .scheduled && NotificationPlanner.hasTime($0) && $0.scheduledDate > now && cal.isDate($0.scheduledDate, inSameDayAs: now) && DayOverview.isListed($0) }
            .map { ($0.title, $0.scheduledDate) }
        guard let next = (events + routines).min(by: { $0.1 < $1.1 }) else { return nil }
        return (next.0, FlexibleTime.clock(next.1))
    }
}
