import Foundation
import SwiftData

/// What is known so far about a routine the user wants.
struct RoutineWish: Codable, Equatable {
    var title: String?
    var category: RoutineCategory = .custom
    /// Calendar weekdays (1 = Sunday). All seven = daily.
    var weekdays: [Int]?
    var timesPerWeek: Int?
    var intervalDays: Int?
    var startDate: Date?
    var dayPart: DayPart?
    var isFlexible: Bool?
    var hour: Int?
    var minute: Int?
    var minutes: Int?
    /// „Feste Uhrzeit" was picked, but not which one.
    var wantsFixedTime = false
}

struct RoutineSetupState: Codable, Equatable {
    /// The first one is being talked about.
    var queue: [RoutineWish]
    var misses = 0
    var savedAt = Date()

    private static let storeKey = "donna_routine_setup"
    static func load(now: Date = Date()) -> RoutineSetupState? {
        guard let data = RoutineSetup.defaults.data(forKey: storeKey), let state = try? JSONDecoder().decode(RoutineSetupState.self, from: data),
              now.timeIntervalSince(state.savedAt) < 24 * 3600 else { return nil }
        return state
    }
    static func save(_ state: RoutineSetupState?) {
        RoutineSetup.defaults.set(state.flatMap { try? JSONEncoder().encode($0) }, forKey: storeKey)
    }
}

/// Setting up routines by talking (feedback from the first alpha evening): „Ich möchte ins Gym"
/// → how often, when, how long → proposal. Rules read the answers, so it works offline and
/// without a key; only a sentence they cannot read goes to the model.
@MainActor
enum RoutineSetup {
    enum Step { case title, rhythm, dayPart, time, length, done }
    struct Reply { var text: String; var quickReplies: [String] = []; var proposalJSON: String?; var state: RoutineSetupState? }

    static let startLabel = "Routinen einrichten"
    static let wishesKey = "donna_routine_wishes"
    /// Where the wishes and the running setup are kept. Test classes run in parallel processes
    /// that all share `UserDefaults.standard` (the app's own domain, the user's too), so while
    /// tests run every process has its own, emptied at start.
    nonisolated static let defaults: UserDefaults = {
        guard TestEnvironment.isRunningTests else { return .standard }
        let name = "donna-tests-\(ProcessInfo.processInfo.processIdentifier)"
        #if os(macOS)
        // Those of earlier test processes that have ended are removed, so none pile up.
        let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Preferences")
        for file in (try? FileManager.default.contentsOfDirectory(atPath: folder.path())) ?? [] where file.hasPrefix("donna-tests-") {
            guard let pid = Int32(file.dropFirst("donna-tests-".count).replacing(".plist", with: "")), kill(pid, 0) != 0 else { continue }
            UserDefaults.standard.removePersistentDomain(forName: String(file.dropLast(".plist".count)))
            try? FileManager.default.removeItem(at: folder.appending(path: file))
        }
        #endif
        let store = UserDefaults(suiteName: name) ?? .standard
        store.removePersistentDomain(forName: name)
        return store
    }()

    // MARK: Starting

    /// The areas picked in onboarding, until they were talked about.
    static var pendingWishes: [RoutineWish] {
        (defaults.stringArray(forKey: wishesKey) ?? []).compactMap(RoutineCategory.init(rawValue:)).map { RoutineWish(category: $0) }
    }

    static func isStart(_ text: String) -> Bool {
        let t = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
        return ["routinen einrichten", "routine einrichten", "neue routine", "neue routinen", "routine anlegen"].contains(t)
    }

    private static let wishing = /\b(möchte|will|würde gerne?|hätte gerne?|wünsche mir|habe vor|hab vor)\b/
    private static let recurring = ["regelmäßig", "öfter", "häufiger", "mehr ", "wieder ", "routine", "anfangen", "pro woche", "die woche", "in der woche", "jeden ", "jede ", "täglich", "immer "]

    /// „Ich möchte ins Gym", „ich will öfter lesen" — but not „ich will morgen um 10 ins Gym".
    static func wish(in text: String) -> RoutineWish? {
        let t = text.lowercased()
        guard !t.hasSuffix("?"), t.firstMatch(of: wishing) != nil, t.firstMatch(of: /\bnicht\b|\bkeine?n?\b/) == nil,
              t.firstMatch(of: /\b(heute|morgen|übermorgen)\b/) == nil, t.firstMatch(of: /\d\s*(uhr)?\s*(-|–|bis)\s*\d/) == nil else { return nil }
        let isRecurring = recurring.contains { t.contains($0) }
        let category = DayAdvisor.category(of: text)
        guard isRecurring || category != .custom else { return nil }
        // A single day with a time is an appointment.
        if !isRecurring, EntryChange.time(in: t) != nil || !weekdays(in: t).isEmpty { return nil }
        var wish = RoutineWish(category: category)
        read(text, into: &wish)
        // A vague wish names no activity: „mehr aus meinen Abenden machen“ is not a routine called
        // „Irgendwie aus meinen abenden“ (check with real Gemini before the alpha). It goes to the model.
        let vague = t.firstMatch(of: /\b(irgendwie|irgendwas|irgendetwas|etwas|was)\b/) != nil || t.firstMatch(of: /\bmehr aus\b.*\bmachen\b/) != nil
        wish.title = vague ? nil : title(in: text)
        guard wish.title != nil || category != .custom || t.contains("routine") else { return nil }
        return wish
    }

    static func start(_ wishes: [RoutineWish], modelContext: ModelContext) -> Reply {
        defaults.removeObject(forKey: wishesKey)
        return ask(RoutineSetupState(queue: wishes.isEmpty ? [RoutineWish()] : wishes), modelContext: modelContext)
    }

    // MARK: Asking

    static func step(_ w: RoutineWish) -> Step {
        if w.title == nil { return .title }
        if w.weekdays == nil, w.timesPerWeek == nil, w.intervalDays == nil { return .rhythm }
        if w.hour == nil, w.isFlexible != true {
            if w.dayPart == nil, !w.wantsFixedTime { return .dayPart }
            return .time
        }
        // Supplements or plants take no time worth asking about.
        return w.minutes == nil && RoutineKind.suggested(for: w.title ?? "") == .build ? .length : .done
    }

    static func ask(_ state: RoutineSetupState, modelContext: ModelContext, prefix: String = "") -> Reply {
        guard let wish = state.queue.first else { return Reply(text: prefix + "Das war alles. Deine Routinen findest du im Tab „Routinen“.") }
        let name = wish.title.map { "„\($0)“" } ?? "die Routine"
        let text: String
        switch step(wish) {
        case .title:
            text = switch wish.category {
            case .sport:     "Welchen Sport möchtest du regelmäßig machen?"
            case .learning:  "Was möchtest du regelmäßig lernen?"
            case .nutrition: "Was möchtest du beim Essen regelmäßig machen?"
            case .skincare:  "Was gehört für dich regelmäßig zur Pflege?"
            default:         "Was möchtest du regelmäßig machen?"
            }
        case .rhythm:  text = "Wie oft möchtest du \(name) einplanen?"
        case .dayPart: text = "Wann passt dir \(name) meistens? Es darf auch wechseln."
        case .time:    text = wish.dayPart == nil ? "Um wie viel Uhr?" : "Immer zur gleichen Zeit, oder soll ich dich am Tag davor fragen?"
        case .length:  text = "Wie lange dauert \(name) ungefähr?"
        case .done:
            let proposal = proposal(for: wish, modelContext: modelContext)
            return Reply(text: prefix + proposal.text, proposalJSON: proposal.json, state: state)
        }
        return Reply(text: prefix + text, quickReplies: quickReplies(for: wish), state: state)
    }

    static func quickReplies(for wish: RoutineWish) -> [String] {
        let options: [String]
        switch step(wish) {
        case .title:
            options = switch wish.category {
            case .sport:     ["Gym", "Laufen", "Yoga"]
            case .learning:  ["Fürs Studium lernen", "Sprache lernen", "Lesen"]
            case .nutrition: ["Gesund frühstücken", "Wasser trinken", "Kochen"]
            case .skincare:  ["Gesichtspflege", "Haarpflege"]
            default:         ["Sport", "Lesen", "Aufräumen"]
            }
        case .rhythm:  options = ["2-mal pro Woche", "3-mal pro Woche", "Jeden 2. Tag", "Täglich"]
        case .dayPart: options = ["Morgens", "Nachmittags", "Abends", "Mal so, mal so", "Feste Uhrzeit"]
        case .time:
            let times = switch wish.dayPart {
            case .morning: ["7:00", "8:00", "9:00"]
            case .midday:  ["12:00", "13:00", "15:00"]
            case .evening: ["18:00", "19:00", "20:00"]
            case nil:      ["8:00", "13:00", "18:00", "20:00"]
            }
            options = wish.wantsFixedTime ? times : times + ["Am Vortag fragen"]
        case .length:  options = ["20 Minuten", "45 Minuten", "1 Stunde", "2 Stunden"]
        case .done:    options = []
        }
        return options + ["Später"]
    }

    // MARK: Answers

    static func isLater(_ text: String) -> Bool { WeeklyCheckIn.isLater(text) }

    /// Something else entirely: the setup steps aside.
    static func isUnrelated(_ text: String) -> Bool {
        if isStart(text) { return true }
        guard WeeklyCheckIn.isUnrelated(text), !text.lowercased().hasPrefix("jeden ") else { return false }
        // An unsure answer („so 2 stunden am tag?") still answers the question (R1-02):
        // a „?" only leaves when the rules read nothing about rhythm, time or length in it.
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasSuffix("?"), !OverviewAnswers.isQuestion(t), !MemoryNote.isQuestion(text),
              OverviewAnswers.detect(text) == nil, AppHelpAnswers.detect(text) == nil else { return true }
        var probe = RoutineWish()
        read(text, into: &probe)
        return probe == RoutineWish()
    }

    /// When an answer brought something new but the same question is still open, say what was
    /// taken, so the repeated question does not look like nothing was understood.
    static func noted(before: RoutineWish?, after: RoutineWish?) -> String {
        guard let before, let after, step(before) == step(after) else { return "" }
        var parts: [String] = []
        if after.dayPart != before.dayPart, let part = after.dayPart {
            parts.append(part == .morning ? "morgens" : part == .midday ? "mittags oder nachmittags" : "abends")
        }
        if after.isFlexible != before.isFlexible, after.isFlexible == true { parts.append("die Uhrzeit darf wechseln") }
        if after.hour != before.hour, let h = after.hour { parts.append(String(format: "um %d:%02d Uhr", h, after.minute ?? 0)) }
        if after.minutes != before.minutes, let n = after.minutes { parts.append(n % 60 == 0 ? (n == 60 ? "1 Stunde" : "\(n / 60) Stunden") : "\(n) Minuten") }
        return parts.isEmpty ? "" : "Notiert: \(parts.joined(separator: ", ")). "
    }

    /// nil = not understood by the rules.
    static func answer(_ text: String, state: RoutineSetupState, now: Date = Date()) -> RoutineSetupState? {
        guard var wish = state.queue.first else { return nil }
        let before = wish
        let asked = step(wish)
        let t = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
        if asked == .title {
            wish.title = title(in: text)
            if wish.category == .custom, let title = wish.title { wish.category = DayAdvisor.category(of: title) }
            read(text, into: &wish, now: now)
        } else {
            read(text, into: &wish, now: now)
            switch asked {
            case .rhythm where wish.timesPerWeek == nil && wish.weekdays == nil && wish.intervalDays == nil:
                if let n = Int(t) ?? numbers[t], (1...7).contains(n) { wish.timesPerWeek = n }
            case .dayPart where t.contains("feste") || t.contains("gleichen zeit"):
                wish.wantsFixedTime = true
            case .dayPart where wish.hour == nil, .time where wish.hour == nil:
                if let h = Int(t), (0...23).contains(h) { wish.hour = h; wish.minute = 0 }
                if t.contains("vortag") || t.contains("davor") || t.contains("fragen") { wish.isFlexible = true }
            case .length where wish.minutes == nil:
                if let n = Int(t), (5...480).contains(n) { wish.minutes = n }
            default: break
            }
        }
        guard wish != before else { return nil }
        var new = state
        new.queue[0] = wish
        new.misses = 0
        new.savedAt = now
        return new
    }

    /// After the proposal card: the next one, or done.
    static func afterProposal(accepted: Bool, state: RoutineSetupState, modelContext: ModelContext) -> Reply {
        var new = state
        let title = new.queue.first?.title
        if !new.queue.isEmpty { new.queue.removeFirst() }
        let prefix = accepted ? "" : title.map { "Alles klar, „\($0)“ lasse ich weg. " } ?? ""
        guard !new.queue.isEmpty else {
            return Reply(text: prefix + (accepted ? "Ändern kannst du das jederzeit im Tab „Routinen“." : "Mit „\(startLabel)“ können wir jederzeit neu anfangen."))
        }
        return ask(new, modelContext: modelContext, prefix: prefix)
    }

    // MARK: Reading by rules

    private static let numbers = ["ein": 1, "eins": 1, "einmal": 1, "zwei": 2, "zweimal": 2, "drei": 3, "dreimal": 3, "vier": 4, "viermal": 4, "fünf": 5, "fünfmal": 5, "sechs": 6, "sechsmal": 6, "sieben": 7]
    private static let dayNames: [(String, Int)] = [("montag", 2), ("dienstag", 3), ("mittwoch", 4), ("donnerstag", 5), ("freitag", 6), ("samstag", 7), ("sonnabend", 7), ("sonntag", 1)]
    private static let dayShort = ["mo": 2, "di": 3, "mi": 4, "do": 5, "fr": 6, "sa": 7, "so": 1]

    static func weekdays(in t: String) -> [Int] {
        var found = Set(dayNames.filter { t.contains($0.0) }.map(\.1))
        // „Mo, Mi und Fr": abbreviations count only as a list, „so" and „do" are also words.
        let short = Set(t.components(separatedBy: CharacterSet.letters.inverted).compactMap { dayShort[$0] })
        if short.count >= 2 { found.formUnion(short) }
        return found.sorted()
    }

    static func read(_ text: String, into wish: inout RoutineWish, now: Date = Date()) {
        var t = text.lowercased()
        if let start = DayWords.start(in: text, now: now) {
            wish.startDate = start
            // „ab Montag dreimal pro Woche": Monday is where it starts, not the rhythm.
            t = t.replacing(/\b(montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonnabend|sonntag|heute|übermorgen|morgen)\b/, with: " ")
        }
        if let m = t.firstMatch(of: /(?:jeden|alle|aller)\s+(\d|zweiten|dritten|vierten|zwei|drei|vier)\.?\s*(?:tage?n?)\b/),
           let n = Int(m.1) ?? ["zweiten": 2, "zwei": 2, "dritten": 3, "drei": 3, "vierten": 4, "vier": 4][String(m.1)], (2...9).contains(n) { wish.intervalDays = n }
        else if t.firstMatch(of: /\btäglich\b|jeden tag|alle tage/) != nil
                    // „2 stunden am tag" means every day (run 2 replay); „am tag davor" is the eve.
                    || t.firstMatch(of: /\b(?:am|pro) tag\b(?!\s*(?:davor|vorher|danach))/) != nil { wish.weekdays = Array(1...7) }
        else if t.firstMatch(of: /werktag|unter der woche|wochentags/) != nil { wish.weekdays = Array(2...6) }
        else if t.contains("am wochenende") { wish.weekdays = [1, 7] }
        else if case let days = weekdays(in: t), !days.isEmpty { wish.weekdays = days }
        else if let m = t.firstMatch(of: /(\d|ein|zwei|drei|vier|fünf|sechs)\s*-?\s*(?:bis\s*\d\s*)?(?:mal|x)\b/), let n = Int(m.1) ?? numbers[String(m.1)], (1...7).contains(n) { wish.timesPerWeek = n }

        let morning = t.firstMatch(of: /\bmorgens\b|\bfrüh\b|vormittag/) != nil
        let midday = t.firstMatch(of: /mittags\b|nachmittag/) != nil && !t.contains("vormittag")
        let evening = t.contains("abend") || t.firstMatch(of: /\bspät(er)?\b/) != nil
        if t.firstMatch(of: /mal so|manchmal|variabel|unterschiedlich|flexibel|verschieden|wechsel|kommt drauf an|kommt darauf an|egal|jedes mal anders/) != nil
            || [morning, midday, evening].filter({ $0 }).count > 1 {
            wish.isFlexible = true
            wish.dayPart = nil
        } else if morning { wish.dayPart = .morning }
        else if midday { wish.dayPart = .midday }
        else if evening { wish.dayPart = .evening }
        if let (h, m) = EntryChange.time(in: t) { wish.hour = h; wish.minute = m; wish.isFlexible = false }

        if let m = t.firstMatch(of: /(\d+)\s*(?:min\b|minuten)/), let n = Int(m.1), (5...480).contains(n) { wish.minutes = n }
        else if t.firstMatch(of: /anderthalb|eineinhalb|1[,.]5\s*(h|std|stunden)/) != nil { wish.minutes = 90 }
        else if t.firstMatch(of: /halbe stunde/) != nil { wish.minutes = 30 }
        else if let m = t.firstMatch(of: /(\d|eine|zwei|drei)\s*(?:h\b|std|stunde)/), let n = Int(m.1) ?? ["eine": 1, "zwei": 2, "drei": 3][String(m.1)] { wish.minutes = min(480, n * 60) }
    }

    /// What is left once everything about time and wanting is taken away.
    static func title(in text: String) -> String? {
        let t = text.lowercased()
        // A button or a sentence about studying names the kind, not the routine (R1-11): „Lernen".
        for phrase in ["fürs studium", "für das studium", "für die uni", "für die schule", "für die prüfung", "für die klausur"] where t.contains(phrase) && t.contains("lern") { return "Lernen" }
        for (word, name) in [("gym", "Gym"), ("fitnessstudio", "Gym"), ("joggen", "Laufen"), ("jogging", "Laufen"), ("laufen gehen", "Laufen"), ("schwimmen gehen", "Schwimmen")] where t.contains(word) { return name }
        let filler = Set("""
        ich möchte will würde gern gerne hätte wünsche mir habe hab vor gehen machen mal so variabel flexibel regelmäßig öfter häufiger mehr wieder routine routinen anfangen mit zu zum zur ins in im an am den dem der die das \
        pro woche wochen jeden jede jedes tag tage täglich werktags wochentags unter wochenende immer ungefähr etwa circa ca so ein eine einen einmal zweimal dreimal viermal fünfmal bis um uhr und oder auch noch bitte \
        morgens früh vormittags vormittag mittags nachmittags nachmittag abends abend min minuten minute std stunde stunden halbe anderthalb lang x egal einfach endlich montag dienstag mittwoch donnerstag freitag samstag sonnabend sonntag \
        montags dienstags mittwochs donnerstags freitags samstags sonntags zwei drei vier fünf sechs dass es sein soll sollte neue neuen dafür dann
        """.split { $0.isWhitespace }.map(String.init))
        let words = text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && Int($0) == nil && !filler.contains($0.lowercased()) }
        guard !words.isEmpty, words.count <= 5 else { return nil }
        let title = words.joined(separator: " ")
        return title.prefix(1).uppercased() + title.dropFirst()
    }

    // MARK: Model, only when the rules found nothing

    static func request(_ text: String, step: Step) -> ModelRequest {
        func nullable(_ type: String) -> [String: Any] { ["type": [type, "null"]] }
        return ModelRequest(
            system: """
            Jemand beschreibt auf Deutsch, wie eine Gewohnheit aussehen soll. Lies nur heraus, was im Satz steht, alles andere null. Erfinde nichts.
            timesPerWeek: 1 bis 7. weekdays: Liste, 1 = Montag bis 7 = Sonntag, nur wenn Tage genannt sind. dayPart: morning, midday oder evening.
            isFlexible: true, wenn die Uhrzeit wechseln soll oder die Person sich nicht festlegen will. hour und minute: nur bei fester Uhrzeit. minutes: Dauer.
            """,
            user: text,
            schema: ["type": "object", "properties": [
                "timesPerWeek": nullable("integer"), "weekdays": ["type": ["array", "null"], "items": ["type": "integer"]],
                "dayPart": nullable("string"), "isFlexible": nullable("boolean"), "hour": nullable("integer"), "minute": nullable("integer"), "minutes": nullable("integer"),
            ] as [String: Any], "required": ["timesPerWeek", "weekdays", "dayPart", "isFlexible", "hour", "minute", "minutes"]])
    }

    static func merge(_ o: [String: Any], into state: RoutineSetupState) -> RoutineSetupState? {
        guard var wish = state.queue.first else { return nil }
        let before = wish
        if let n = o["timesPerWeek"] as? Int, (1...7).contains(n) { wish.timesPerWeek = n }
        if let days = (o["weekdays"] as? [Int])?.filter({ (1...7).contains($0) }), !days.isEmpty { wish.weekdays = days.map { $0 % 7 + 1 } }
        if let part = (o["dayPart"] as? String).flatMap(DayPart.init(rawValue:)) { wish.dayPart = part }
        if o["isFlexible"] as? Bool == true { wish.isFlexible = true }
        if let h = o["hour"] as? Int, (0...23).contains(h) { wish.hour = h; wish.minute = min(59, max(0, o["minute"] as? Int ?? 0)) }
        if let n = o["minutes"] as? Int, (5...480).contains(n) { wish.minutes = n }
        guard wish != before else { return nil }
        var new = state
        new.queue[0] = wish
        new.misses = 0
        return new
    }

    /// What a model's proposal already says; used when its rhythm makes no sense.
    static func wish(from json: [String: Any]) -> RoutineWish {
        var wish = RoutineWish(title: json["title"] as? String, category: (json["category"] as? String).flatMap(RoutineCategory.init(rawValue:)) ?? .custom)
        if wish.category == .custom, let title = wish.title { wish.category = DayAdvisor.category(of: title) }
        wish.minutes = json["durationMinutes"] as? Int
        if json["isFlexible"] as? Bool == true { wish.isFlexible = true }
        else if let hour = json["preferredTimeHour"] as? Int { wish.hour = hour; wish.minute = json["preferredTimeMinute"] as? Int ?? 0 }
        wish.dayPart = (json["dayPart"] as? String).flatMap(DayPart.init(rawValue:))
        wish.startDate = (json["startDate"] as? String).flatMap { DateFormatter.isoDate.date(from: $0) }
        return wish
    }

    static func hasRhythm(_ json: [String: Any]) -> Bool {
        if let n = json["intervalDays"] as? Int, (2...30).contains(n) { return true }
        switch (json["frequency"] as? String).flatMap(RoutineFrequency.init(rawValue:)) {
        case .daily, .weekdays, .weekly: return true
        case .custom: return (json["weekdays"] as? [Int])?.isEmpty == false
        case nil: return false
        }
    }

    // MARK: Proposal

    static func proposal(for wish: RoutineWish, modelContext: ModelContext) -> (text: String, json: String) {
        let days = wish.intervalDays != nil ? [] : wish.weekdays ?? suggestedDays(wish.timesPerWeek ?? 7, modelContext: modelContext)
        let isDaily = days.count == 7
        var json: [String: Any] = ["type": "createRoutine", "title": wish.title ?? "Routine", "category": wish.category.rawValue,
                                   "frequency": isDaily ? "daily" : "custom", "durationMinutes": wish.minutes ?? (RoutineKind.suggested(for: wish.title ?? "") == .build ? 30 : 5)]
        if let interval = wish.intervalDays { json["intervalDays"] = interval }
        else if !isDaily { json["weekdays"] = days.map { ($0 + 5) % 7 + 1 }.sorted() }   // 1 = Monday, as in buildCommand
        if let start = wish.startDate ?? (wish.intervalDays != nil ? firstDay(of: wish) : nil) { json["startDate"] = DateFormatter.isoDate.string(from: start) }
        if wish.isFlexible == true { json["isFlexible"] = true }
        else if let hour = wish.hour { json["preferredTimeHour"] = hour; json["preferredTimeMinute"] = wish.minute ?? 0 }
        if let part = wish.dayPart { json["dayPart"] = part.rawValue }
        let data = (try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])) ?? Data()
        let string = String(decoding: data, as: UTF8.self)
        return (ProposalDraft(json: string)?.summary ?? "Routine „\(wish.title ?? "")“ anlegen?", string)
    }

    /// Today, unless its time has already passed.
    private static func firstDay(of wish: RoutineWish, now: Date = Date()) -> Date {
        let cal = Calendar.current
        guard let hour = wish.hour, wish.isFlexible != true, let start = cal.date(bySettingHour: hour, minute: wish.minute ?? 0, second: 0, of: now), start < now else { return now }
        return cal.date(byAdding: .day, value: 1, to: now) ?? now
    }

    /// Evenly spread, on the days with the fewest entries.
    static func suggestedDays(_ count: Int, modelContext: ModelContext, ignoring own: UUID? = nil, now: Date = Date()) -> [Int] {
        guard (1..<7).contains(count) else { return Array(1...7) }
        let cal = Calendar.current
        let until = now.addingTimeInterval(14 * 86_400)
        var load = [Int: Int]()
        for event in ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events
        where event.startTime > now && event.startTime < until && !event.isAnnual && !event.spansWholeDay {
            load[cal.component(.weekday, from: event.startTime), default: 0] += 1
        }
        for routine in ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []) where routine.isActive && routine.frequency == .custom && routine.id != own {
            routine.weekdays.forEach { load[$0, default: 0] += 1 }
        }
        // Positions 0 = Monday … 6 = Sunday, the pattern shifted through the week.
        let pattern = [1: [0], 2: [0, 3], 3: [0, 2, 4], 4: [0, 1, 3, 4], 5: [0, 1, 2, 3, 4], 6: [0, 1, 2, 3, 4, 5]][count] ?? [0]
        let options = (0..<7).map { shift in pattern.map { ($0 + shift) % 7 } }
        func weight(_ days: [Int]) -> Int { days.reduce(0) { $0 + (load[($1 + 1) % 7 + 1] ?? 0) } }
        let best = options.min { weight($0) < weight($1) } ?? pattern
        return best.map { ($0 + 1) % 7 + 1 }.sorted()
    }
}
