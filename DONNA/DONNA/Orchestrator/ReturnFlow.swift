import Foundation
import SwiftData

/// Coming back after days away (run 3, R3-06, R3-18): no old hints, no old questions, no normal
/// briefing, but one message: „Schön, dass du da bist. Was soll diese Woche bleiben?" with the
/// routines as buttons. What is not chosen is paused after one card, never deleted.
/// „Muss sein" is never offered and never paused this way.
@MainActor
enum ReturnFlow {
    static let lastActiveKey = "donna_last_active"
    static let returnDayKey = "donna_return_day"
    static let silentDays = 5
    static let opening = "Schön, dass du da bist."
    static let question = "Was soll diese Woche bleiben?"
    static let more = "Sonst „Fertig“."
    static let finishLabel = "Fertig"
    static let leaveLabel = "Alles so lassen"

    // MARK: - Days away

    /// The app was opened (never the background refresh). True on the day of the first start
    /// after five or more days without the app.
    @discardableResult
    static func noteOpening(now: Date, defaults: UserDefaults = .standard) -> Bool {
        if let last = defaults.object(forKey: lastActiveKey) as? Double,
           now.timeIntervalSince1970 - last >= Double(silentDays) * 86_400 {
            defaults.set(DateFormatter.isoDate.string(from: now), forKey: returnDayKey)
        }
        defaults.set(now.timeIntervalSince1970, forKey: lastActiveKey)
        return isReturnDay(now: now, defaults: defaults)
    }

    /// A button on a notification counts like opening the app.
    static func noteActivity(now: Date, defaults: UserDefaults = .standard) {
        defaults.set(now.timeIntervalSince1970, forKey: lastActiveKey)
    }

    static func isReturnDay(now: Date, defaults: UserDefaults = .standard) -> Bool {
        defaults.string(forKey: returnDayKey) == DateFormatter.isoDate.string(from: now)
    }

    // MARK: - The routines

    /// What can pause: active routines that are not „Muss sein".
    static func choosable(modelContext: ModelContext) -> [Routine] {
        ((try? modelContext.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []).filter { $0.isActive && $0.kind != .must }
    }

    private static func musts(modelContext: ModelContext) -> [Routine] {
        ((try? modelContext.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []).filter { $0.isActive && $0.kind == .must }
    }

    private static func names(_ titles: [String]) -> String {
        titles.map { "„\($0)“" }.formatted(.list(type: .and).locale(Locale(identifier: "de_DE")))
    }

    /// The offer after the warm opening; nil without routines to choose from.
    static func offer(modelContext: ModelContext) -> String? {
        guard !choosable(modelContext: modelContext).isEmpty else { return nil }
        let must = musts(modelContext: modelContext).map(\.title)
        let stays = must.isEmpty ? "" : " \(names(must)) \(must.count == 1 ? "läuft" : "laufen") als „Muss sein“ weiter."
        return "\(question) Tipp an, was bleiben soll, dann „\(finishLabel)“. Der Rest macht Pause, gelöscht wird nichts.\(stays)"
    }

    static func buttons(modelContext: ModelContext, besides kept: [UUID] = []) -> [String] {
        choosable(modelContext: modelContext).filter { !kept.contains($0.id) }.map(\.title) + [finishLabel, leaveLabel]
    }

    /// The one message on the first start after days away.
    static func welcome(modelContext: ModelContext, now: Date) -> Hint? {
        guard let offer = offer(modelContext: modelContext) else { return nil }
        let actions = buttons(modelContext: modelContext).map { HintAction(label: $0, effect: .say, value: $0) }
        return Hint(key: "return_\(DateFormatter.isoDate.string(from: now))", kind: .recovery, text: "\(opening) \(offer)", actions: actions)
    }

    /// The welcome, or one of the replies while choosing.
    static func isOffer(_ message: ChatMessage) -> Bool {
        message.role == .assistant && (message.content.contains(question) || message.content.hasSuffix(more))
    }

    // MARK: - Warm sentences

    enum Warm { case away, lost, smaller }

    /// „sorry ich war total weg", „ich weiß nicht wo ich anfangen soll", „können wir das kleiner machen?".
    static func warm(_ text: String) -> Warm? {
        let t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if t.firstMatch(of: /\b(kleiner|weniger)\s+(machen|planen|vornehmen)\b|\b(runterfahren|zurückfahren)\b|\bweniger\s+routinen\b/) != nil
            && t.firstMatch(of: /\b(schrift|text|bild|termin\w*|aufgabe\w*)\b/) == nil { return .smaller }
        // „ist das zu viel?" asks about the plan: not a call for a smaller week.
        let asksAboutPlan = t.firstMatch(of: /^(ist|wäre|wär|sind|wird|würde)\b/) != nil
        if !asksAboutPlan, t.firstMatch(of: /\bwo\s+(ich\s+)?(soll\s+ich\s+)?anfangen\b|\bwomit\s+(soll\s+ich\s+)?anfangen\b|\b(alles|das|es)\s+(ist\s+|wird\s+)?(mir\s+)?(gerade\s+|grad\s+|einfach\s+)?(alles\s+)?zu\s+viel\b|\bmir\s+(ist|wird)\s+(das\s+|es\s+)?(gerade\s+|grad\s+)?(alles\s+)?zu\s+viel\b|\büberforder\w*/) != nil { return .lost }
        if t.firstMatch(of: /^(sorry|sry|entschuldig\w*)?[,.!\s]*(ich\s+)?(war|bin)\s+((total|ganz|lange|länger|komplett|völlig|echt|so|einfach|ein\s+paar\s+tage|eine\s+weile|ne\s+weile)\s+)*weg\b/) != nil
            || t.firstMatch(of: /\bhab\w*\s+(\w+\s+)?alles\s+schleifen\s+lassen\b/) != nil
            || t.firstMatch(of: /^(hallo\s+|hi\s+)?(ich\s+)?bin\s+wieder\s+da\b/) != nil { return .away }
        return nil
    }

    /// `asked`: the question is already open, so it is not repeated in full.
    static func warmAnswer(_ kind: Warm, modelContext: ModelContext, asked: Bool = false) -> String {
        let lead = switch kind {
        case .away:    "Schön, dass du wieder da bist. Nichts ist verloren, wir fangen einfach von hier an."
        case .lost:    "Das ist völlig in Ordnung. Wir machen es klein."
        case .smaller: "Gern, machen wir es kleiner."
        }
        guard let offer = offer(modelContext: modelContext) else { return lead + " Wenn du magst, schauen wir zusammen, was heute ansteht." }
        return lead + " " + (asked ? "Tipp an, was bleiben soll. \(more)" : offer)
    }

    // MARK: - Choosing

    enum Answer {
        case keep(Routine)
        case only([Routine])
        case finish
        case leaveAll
        case unrelated
    }

    static func read(_ text: String, modelContext: ModelContext) -> Answer {
        let t = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!\n"))
        if [finishLabel.lowercased(), "fertig", "das wars", "das war's", "passt so", "reicht", "mehr nicht"].contains(t) { return .finish }
        if [leaveLabel.lowercased(), "alles lassen", "alles bleibt", "alles behalten", "nichts ändern", "lass alles so", "so lassen"].contains(t) { return .leaveAll }
        let routines = choosable(modelContext: modelContext)
        let words = t.components(separatedBy: CharacterSet.letters.inverted).filter { $0.count >= 3 }
        let named = routines.filter { r in
            let own = EntryTalk.meaningfulWords(in: r.title.lowercased(), keepAll: true)
            return t == r.title.lowercased() || (!own.isEmpty && own.allSatisfy { o in words.contains { EntryTalk.fits($0, o) } })
        }
        // Words beyond the names, „bleibt", „nur noch" and the like mean something else.
        let known: Set<String> = ["nur", "noch", "und", "bleibt", "bleiben", "soll", "sollen", "behalten", "lassen", "auch", "bitte", "die", "das", "den", "mal",
                                  "erstmal", "vorerst", "diese", "woche", "reicht", "genug", "mehr", "nicht"]
        let mustNames = musts(modelContext: modelContext).flatMap { EntryTalk.meaningfulWords(in: $0.title.lowercased(), keepAll: true) }
        let rest = words.filter { w in !known.contains(w) && !named.contains { r in EntryTalk.meaningfulWords(in: r.title.lowercased(), keepAll: true).contains { EntryTalk.fits(w, $0) } }
            && !mustNames.contains { EntryTalk.fits(w, $0) } }
        guard !named.isEmpty, rest.isEmpty else { return .unrelated }
        if t.firstMatch(of: /\b(nur\s+noch|nur|reicht|genug)\b/) != nil || named.count > 1 { return .only(named) }
        return .keep(named[0])
    }

    /// The card that pauses what was not chosen; nil json = nothing to pause.
    static func finish(kept: [UUID], modelContext: ModelContext) -> (text: String, json: String?) {
        let routines = choosable(modelContext: modelContext)
        let pause = routines.filter { !kept.contains($0.id) }
        guard !pause.isEmpty else { return ("Gut, dann bleibt alles, wie es ist.", nil) }
        let stay = routines.filter { kept.contains($0.id) }.map(\.title) + musts(modelContext: modelContext).map(\.title)
        let staying = stay.isEmpty ? "" : "Diese Woche \(stay.count == 1 ? "bleibt" : "bleiben") \(names(stay)). "
        let text = "\(staying)Pause machen \(names(pause.map(\.title)))? Gelöscht wird nichts. Zurück holst du sie unter „Routinen“, dort ist jede Routine einzeln wieder einschaltbar."
        let json = SimpleEntry.encode(["type": "pauseRoutines", "routineIDs": pause.map(\.id.uuidString)])
        return (text, json)
    }

    static let leaveAllText = "Gut, dann bleibt alles, wie es ist. Wenn es dir zu viel wird, schreib einfach „kleiner machen“."
}
