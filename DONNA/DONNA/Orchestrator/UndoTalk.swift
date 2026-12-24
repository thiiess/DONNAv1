import Foundation

/// „doch nicht", „mach das rückgängig", „nimm das zurück" after a change (run 1, R1-06).
/// Read on the device. DONNA names the last change and asks once, as an ordinary proposal
/// card; the undo itself runs through CommandHandler only after „Bestätigen" or „ja".
/// While a proposal is open, „doch nicht" still rejects it (ProposalTalk), it never gets here.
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
