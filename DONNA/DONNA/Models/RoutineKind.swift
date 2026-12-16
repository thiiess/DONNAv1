import Foundation

/// What a routine is for. It decides how DONNA reminds, what happens when it is missed and
/// how it counts for the light.
enum RoutineKind: String, Codable, CaseIterable {
    /// Sport, learning: may be missing now and then, shorter counts.
    case build
    /// Supplements, teeth, the cat: done or not, and over at the end of the day.
    case must
    /// Plants, bed linen: some days after the last time, stays open until done.
    case due

    var title: String {
        switch self {
        case .build: "Aufbauen"
        case .must:  "Muss sein"
        case .due:   "Wenn fällig"
        }
    }
    var explanation: String {
        switch self {
        case .build: "Darf mal ausfallen, und kürzer zählt auch. Zum Beispiel Sport oder Lernen."
        case .must:  "Erledigt oder nicht, ohne Nachholen. DONNA erinnert bis zu dreimal. Zum Beispiel Vitamine oder Zähneputzen."
        case .due:   "Bleibt offen, bis es erledigt ist. Das nächste Mal zählt ab dem letzten Mal. Zum Beispiel Pflanzen gießen."
        }
    }
    /// Added to a proposal, so it says what kind it will be.
    var note: String {
        switch self {
        case .build: ""
        case .must:  " Das ist etwas, das sein muss: Ich erinnere bis zu dreimal."
        case .due:   " Das nächste Mal zählt immer ab dem letzten Mal."
        }
    }

    private static let mustWords = ["kreatin", "creatin", "vitamin", "tablette", "medikament", "medizin", "supplement", "magnesium", "omega", "zähne", "zahnseide", "zahnspange", "kontaktlinsen", "füttern", "gassi", "müll", "augentropfen", "nasenspray", "inhalieren", "blutdruck", "antibioti", "insulin"]
    private static let dueWords = ["gießen", "giessen", "bettwäsche", "handtücher", "filter", "staubsaug", "entkalken", "wischen", "fenster putzen", "bad putzen", "küche putzen", "kühlschrank", "wäsche waschen", "haare schneiden", "düngen", "abtauen"]

    static func suggested(for title: String) -> RoutineKind {
        let t = title.lowercased()
        if mustWords.contains(where: t.contains) || t.split(separator: " ").contains(where: { $0 == "pille" || $0 == "d3" }) { return .must }
        return dueWords.contains(where: t.contains) ? .due : .build
    }

    /// From a proposal. „Wenn fällig" needs a distance in days, otherwise the rhythm decides.
    static func resolve(_ json: [String: Any]) -> RoutineKind {
        let kind = (json["kind"] as? String).flatMap(RoutineKind.init(rawValue:)) ?? suggested(for: json["title"] as? String ?? "")
        return kind == .due && interval(json) == nil ? .build : kind
    }
    static func interval(_ json: [String: Any]) -> Int? {
        if let days = json["intervalDays"] as? Int, days > 1 { return days }
        return json["frequency"] as? String == "weekly" ? 7 : nil
    }
}
