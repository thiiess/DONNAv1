import Foundation

/// „erinner mich morgen um 9 an den Anruf bei Oma", and after `Politeness` also
/// „Können Sie mich bitte morgen um 9 an … erinnern?": a task with a time, read on the device.
/// Strict: one day at most, one clear time, a short title, nothing that sounds like a change,
/// a rhythm or a question. Anything else goes the old way.
enum ReminderTalk {
    static func read(_ text: String, now: Date = Date()) -> (text: String, json: String)? {
        var t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
        guard !t.hasSuffix("?"), !DayWords.isRecurring(t),
              let m = t.firstMatch(of: /^(?:bitte\s+)?erinnere?\s+mich\s+(?:bitte\s+)?(.+)$/) else { return nil }
        let rest = String(m.1)
        guard rest.firstMatch(of: /\b(nicht|nie|kein\w*|lösch\w*|verschieb\w*|verleg\w*|absag\w*|jede[nrs]?|alle|immer|oder|vielleicht|wann|was|wie|halb|viertel|gegen|ungefähr|etwa)\b/) == nil
        else { return nil }

        // The time: „um 9", „um 9:30", „9 uhr", „9.30 uhr". Exactly one.
        let times = rest.matches(of: /\bum\s+(\d{1,2})(?:[:.](\d{2}))?(?:\s*uhr)?\b|\b(\d{1,2})(?:[:.](\d{2}))?\s*uhr\b/)
        guard times.count == 1, let time = times.first else { return nil }
        guard let hour = Int(time.1 ?? time.3 ?? ""), (0...23).contains(hour) else { return nil }
        let minute = Int(time.2 ?? time.4 ?? "0") ?? -1
        guard (0...59).contains(minute) else { return nil }

        // The day: one or none. None means today, if the time is still ahead.
        let days = Set(DayWords.hits(in: rest, now: now).map(\.day))
        guard days.count <= 1 else { return nil }
        let cal = Calendar.current
        let day = days.first ?? cal.startOfDay(for: now)
        guard let due = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day), due > now else { return nil }

        // What: „an den Anruf", „daran, die Miete zu überweisen".
        var what = rest
        what.removeSubrange(time.range)
        let dayWords = /\b(am\s+)?(heute|übermorgen|morgen|montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag|mo|di|mi|do|fr|sa)\b|\b(am\s+)?\d{1,2}\.\s?\d{1,2}\.(\d{2,4})?/
        what = what.replacing(dayWords, with: " ")
        what = what.replacing(/[,\s]+/, with: " ").trimmingCharacters(in: .whitespaces)
        var words: [String]
        var verb: String?
        if let d = what.firstMatch(of: /^daran\s+(.+)\s+zu\s+([a-zäöüß]+)$/) {
            words = String(d.1).split(separator: " ").map(String.init)
            verb = String(d.2)
        } else if let a = what.firstMatch(of: /^an\s+(.+)$/) {
            words = String(a.1).split(separator: " ").map(String.init)
        } else {
            return nil
        }
        if let first = words.first, ["den", "die", "das", "dem", "der", "meinen", "meine", "mein", "meinem", "meiner"].contains(first) { words.removeFirst() }
        guard (1...6).contains(words.count), words.allSatisfy({ $0.allSatisfy { $0.isLetter || $0 == "-" } }),
              !["mich", "dich", "es", "das", "dran"].contains(words[0]) else { return nil }
        // „Anruf bei meiner Tochter": small words stay small after the first one.
        let small: Set<String> = ["meiner", "meine", "meinen", "meinem", "mein", "der", "die", "das", "dem", "den", "des"]
        let title = SimpleEntry.title(words).split(separator: " ").enumerated()
            .map { $0.offset > 0 && small.contains($0.element.lowercased()) ? $0.element.lowercased() : String($0.element) }
            .joined(separator: " ") + (verb.map { " " + $0 } ?? "")

        let json = SimpleEntry.encode(["type": "createTask", "title": title, "dueDate": DateFormatter.isoDate.string(from: day),
                                       "dueHour": hour, "dueMinute": minute, "priority": "none"])
        return (ProposalDraft(json: json, now: now)?.summary ?? title, json)
    }
}

import SwiftData

extension ReminderTalk {
    /// „erinner mich morgen um 18 uhr an die steuer" while „Steuerunterlagen sortieren" is open:
    /// a reminder for that task, never a second one (run 3, R3-07). nil = no open task fits.
    /// An empty json means the task is already there at that time: only a sentence.
    @MainActor
    static func forOpenTask(_ json: String, modelContext: ModelContext, now: Date = Date()) -> (text: String, json: String)? {
        guard let data = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let title = data["title"] as? String, let dayText = data["dueDate"] as? String,
              let day = DateFormatter.isoDate.date(from: dayText), let hour = data["dueHour"] as? Int else { return nil }
        let minute = data["dueMinute"] as? Int ?? 0
        let words = EntryTalk.meaningfulWords(in: title.lowercased())
        guard !words.isEmpty else { return nil }
        let fitting = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []).filter { task in
            guard task.status == .open else { return false }
            let own = EntryTalk.meaningfulWords(in: task.title.lowercased(), keepAll: true)
            return words.allSatisfy { w in own.contains { EntryTalk.fits(w, $0) } }
        }
        guard let task = fitting.min(by: { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }) else { return nil }
        let cal = Calendar.current
        guard let due = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { return nil }
        let when = "\(EntryTalk.dayPhrase(due, now: now)) um \(String(format: "%02d:%02d", hour, minute)) Uhr"
        if task.dueTimeIncluded, task.dueDate == due {
            return ("„\(task.title)“ steht schon für \(when) drin. Die Erinnerung kommt eine halbe Stunde vorher.", "")
        }
        let update = SimpleEntry.encode(["type": "updateTask", "taskID": task.id.uuidString, "title": task.title,
                                         "dueDate": dayText, "dueHour": hour, "dueMinute": minute])
        return ("„\(task.title)“ steht schon in deinen Aufgaben. Soll ich sie auf \(when) legen, damit die Erinnerung dann kommt?", update)
    }
}
