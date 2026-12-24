import Foundation

/// „doch nicht", „mach das rückgängig", „nimm das zurück" after a change (run 1, R1-06).
/// Read on the device. DONNA names the last change and asks once, as an ordinary proposal
/// card; the undo itself runs through CommandHandler only after „Bestätigen" or „ja".
/// While a proposal is open, „doch nicht" still rejects it (ProposalTalk), it never gets here.
@MainActor
enum UndoTalk {
    static func isTakeBack(_ text: String) -> Bool {
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!,"))
        // Questions („wie mache ich das rückgängig?") are help; „nicht rückgängig machen" the opposite.
        guard !t.hasSuffix("?"), !OverviewAnswers.isQuestion(t), t.firstMatch(of: /nicht\s+(rückgängig|zurück)/) == nil else { return false }
        let words = t.split(whereSeparator: { !$0.isLetter }).count
        if t.firstMatch(of: /\b(rückgängig|zurücknehmen|zurück\s+nehmen|undo)\b/) != nil
            || t.firstMatch(of: /\bnimm\s+(das|es|den|die)?\s*(letzte\s+)?(änderung\s+)?(bitte\s+)?(wieder\s+)?zurück\b/) != nil {
            return words <= 8
        }
        // „doch nicht", „ach doch nicht", „nee, doch lieber nicht"
        return words <= 5 && t.firstMatch(of: /(^|\W)doch\s+(lieber\s+)?nicht$/) != nil
    }

    /// What is named before „doch nicht": „kino doch nicht" → ["kino"]. Empty for „ach doch nicht".
    static func named(in text: String) -> [String] {
        let t = text.lowercased()
        guard let cut = t.firstMatch(of: /(doch\s+(lieber\s+)?nicht|rückgängig|zurück)/) else { return [] }
        let filler: Set<String> = ["ach", "nee", "ne", "nein", "oh", "ok", "okay", "hm", "hmm", "also", "das", "den", "die", "der", "es", "dann", "ups", "mist",
                                   "bitte", "mach", "nimm", "mal", "wieder", "letzte", "änderung", "lieber", "doch", "ja", "sorry", "äh", "öhm", "jetzt", "eben"]
        return t[..<cut.range.lowerBound].components(separatedBy: CharacterSet.letters.inverted)
            .filter { $0.count >= 3 && !filler.contains($0) }
    }

    /// Whether the last change („Termin „Kino mit Tobi“ erstellt") is about the named words.
    static func label(_ label: String?, concerns words: [String]) -> Bool {
        guard let label = label?.lowercased() else { return false }
        let titleWords = EntryTalk.meaningfulWords(in: label, keepAll: true)
        let wanted = EntryTalk.meaningfulWords(in: words.joined(separator: " "))
        return !wanted.isEmpty && wanted.allSatisfy { w in titleWords.contains { EntryTalk.fits(w, $0) } }
    }

    /// The card for the change that can be taken back now, or what to say if there is none.
    static func offer(label: String?, revision: Int) -> (text: String, json: String?) {
        guard let label else { return ("Da gibt es gerade nichts zurückzunehmen. Alles bleibt, wie es ist.", nil) }
        return ("Zurücknehmen: \(label)? Dann ist es wieder wie vorher.", #"{"revision":\#(revision),"type":"undo"}"#)
    }

    /// The revision the card was made for, nil if the JSON is not an undo card.
    static func revision(in json: String) -> Int? {
        guard let data = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], data["type"] as? String == "undo" else { return nil }
        return data["revision"] as? Int
    }
}
