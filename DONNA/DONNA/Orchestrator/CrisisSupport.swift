import Foundation

/// Safety net for messages that clearly speak of wanting to die or to hurt oneself.
///
/// DONNA is a calendar assistant, not crisis support. When such a message arrives it does
/// not propose anything; it answers on-device with a short, calm text that points to people
/// who can help. The phrase list is deliberately narrow: exhaustion such as "Ich schaffe
/// das heute nicht" still leads to the recovery day. Numbers checked 12.12.2026
/// (TelefonSeelsorge, hamburg.de Krisenhilfe).
enum CrisisSupport {

    static func detect(_ text: String) -> Bool {
        let t = text.lowercased()
        let phrases = [
            "nicht mehr leben", "will sterben", "möchte sterben", "will tot sein", "wäre lieber tot",
            "mich umbringen", "umbringen will", "suizid", "selbstmord", "mir etwas antun", "mir was antun",
            "mich töten", "nicht mehr aufwachen", "allem ein ende setzen", "mir das leben nehmen",
        ]
        return phrases.contains { t.contains($0) }
    }

    static let answer = "Das klingt gerade sehr schwer, und das ist wichtiger als jeder Termin. Bei der TelefonSeelsorge kannst du jederzeit anonym und kostenlos mit jemandem sprechen: 0800 111 0 111, 0800 111 0 222 oder 116 123, auch im Chat über telefonseelsorge.de. Wenn du in akuter Gefahr bist, ruf bitte die 112 an."
}
