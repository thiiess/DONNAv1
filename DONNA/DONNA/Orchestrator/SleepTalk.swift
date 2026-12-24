import Foundation
import SwiftData

/// „schlafen 8-15 morgen", „ich schlaf tagsüber von 7 bis 14 uhr" (run 2, R2-07, R2-20): sleep is
/// never an appointment. DONNA offers to change the usual sleep window and says that it counts for
/// every day; there is no sleep window for a single day.
@MainActor
enum SleepTalk {
    /// An empty `json` means: nothing to change, only say `text`.
    static func proposal(in text: String, modelContext: ModelContext) -> (text: String, json: String)? {
        let t = text.lowercased()
        // The word itself, not „Mittagsschlaf" or „Schlafanzug".
        guard !t.hasSuffix("?"), t.firstMatch(of: /\b(schlafen|schlaf|schlafe|schläft|pennen|penne|schlafzeit|schlaffenster)\b/) != nil,
              t.firstMatch(of: /\b(nicht|kein|keine|konnte|kann|schlecht|gut)\b/) == nil,
              let span = EntryChange.span(in: t) else { return nil }
        let wake = (span.hour * 60 + span.minute + span.minutes) % 1440
        let json: [String: Any] = ["type": "setSleepWindow", "bedtimeHour": span.hour, "bedtimeMinute": span.minute,
                                   "wakeHour": wake / 60, "wakeMinute": wake % 60]
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]) else { return nil }
        let oneDay = DayWords.isRecurring(text) ? "" : (DayWords.hits(in: text).isEmpty && !t.contains("tagsüber") ? "" : " Eine Schlafzeit nur für einen Tag gibt es nicht.")
        let current = ((try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []).max { $0.date < $1.date }
        let cal = Calendar.current
        // Replay of run 2: the same window again is no change, it is only said (empty json).
        if let current, cal.component(.hour, from: current.bedtime) == span.hour, cal.component(.minute, from: current.bedtime) == span.minute,
           cal.component(.hour, from: current.wakeTime) * 60 + cal.component(.minute, from: current.wakeTime) == wake {
            return ("Deine Schlafzeit ist schon \(FlexibleTime.clock(current.bedtime))–\(FlexibleTime.clock(current.wakeTime)) Uhr, jeden Tag. Da muss ich nichts ändern.", "")
        }
        let before = current.map { " Bisher: \(FlexibleTime.clock($0.bedtime))–\(FlexibleTime.clock($0.wakeTime)) Uhr." } ?? ""
        let range = "\(String(format: "%02d:%02d", span.hour, span.minute))–\(String(format: "%02d:%02d", wake / 60, wake % 60))"
        return ("Deine Schlafzeit auf \(range) Uhr ändern? Das gilt dann für jeden Tag.\(oneDay)\(before)", String(decoding: data, as: UTF8.self))
    }
}

/// „Können Sie mich bitte …", „Ich habe am Dienstag einen Termin beim Hausarzt" (R2-08): the polite
/// wrapping comes off before the device reads the sentence. Strict: only these forms, and only if
/// the rest reads as an entry; otherwise the sentence goes the old way.
enum Politeness {
    static func unwrapped(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var changed = false
        func cut<Output>(_ regex: Regex<Output>) {
            if let m = t.firstMatch(of: regex) { t.removeSubrange(m.range); changed = true }
        }
        // „Guten Tag." in front of a request.
        cut(/^(?i)(guten\s+(tag|morgen|abend)|hallo|liebe donna)[.,!]?\s+(?=\S)/)
        // „Ich habe am Dienstag um 10:30 Uhr einen Termin beim Hausarzt, Dr. Meier." → „Hausarzt, Dr. Meier am Dienstag um 10:30 Uhr"
        if let m = t.firstMatch(of: /^(?i)ich\s+(habe|hab)\s+(.+?)\s+(einen|nen)\s+termin\s+(beim|bei\s+der|bei\s+dem|bei|im|in\s+der|zum|zur)\s+(.+?)[.!]?$/) {
            // „Hausarzt, Dr. Meier" → „Hausarzt Dr Meier": commas and dots would split the sentence.
            let who = m.5.replacingOccurrences(of: ",", with: " ").replacingOccurrences(of: ".", with: " ")
                .split(separator: " ").joined(separator: " ")
            t = "\(who) \(m.2)"
            changed = true
        }
        // „Können Sie mich bitte morgen um 9 an den Anruf erinnern?" → „erinner mich morgen um 9 an den Anruf"
        if let m = t.firstMatch(of: /^(?i)(?:können|könnten|würden|kannst|könntest|würdest)\s+(?:sie|du)\s+mich\s+(?:bitte\s+)?(.+?)\s+erinnern\s*\??\s*(?:bitte|danke)?[.!?]?$/) {
            t = "erinner mich \(m.1)"
            changed = true
        }
        cut(/(?i)[,\s]+(bitte|danke|vielen dank)[.!]?$/)
        cut(/^(?i)bitte[,\s]+/)
        return changed ? t.trimmingCharacters(in: CharacterSet(charactersIn: " .")) : nil
    }
}
