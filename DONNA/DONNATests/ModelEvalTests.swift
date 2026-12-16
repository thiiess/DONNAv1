import XCTest
import SwiftData
@testable import DONNA

/// Measures the real models with invented sentences. Skipped unless asked for, because it
/// uses the network and Gemini's free quota:
///   TEST_RUNNER_DONNA_EVAL=1 xcodebuild test -only-testing:DONNATests/ModelEvalTests …
/// TEST_RUNNER_DONNA_EVAL=apple measures entry changes with the on-device model instead.
@MainActor
final class ModelEvalTests: XCTestCase {

    private let mode = ProcessInfo.processInfo.environment["DONNA_EVAL"]
    private let cal = Calendar.current

    private func iso(_ days: Int) -> String {
        DateFormatter.isoDate.string(from: cal.date(byAdding: .day, value: days, to: Date())!)
    }

    private func germanDay(_ days: Int) -> String {
        cal.date(byAdding: .day, value: days, to: Date())!.formatted(Date.FormatStyle(locale: Locale(identifier: "de_DE")).day().month(.wide))
    }

    private struct ChatCase { let text: String; let type: String?; var expect: [String: AnyHashable] = [:] }

    func testChatProposals() async throws {
        try XCTSkipUnless(mode == "1", "set TEST_RUNNER_DONNA_EVAL=1")
        let cases: [ChatCase] = [
            .init(text: "Zahnarzt morgen um 10 Uhr für 45 Minuten", type: "createEvent", expect: ["date": iso(1), "startHour": 10, "endHour": 10, "endMinute": 45]),
            .init(text: "Erinnere mich morgen um 15 Uhr daran, Oma anzurufen", type: "createTask", expect: ["dueDate": iso(1), "dueHour": 15]),
            .init(text: "Ich muss noch Milch kaufen", type: "createTask"),
            .init(text: "Aufgabe: Hausarbeit abgeben bis übermorgen", type: "createTask", expect: ["dueDate": iso(2)]),
            .init(text: "Neue Routine: montags und donnerstags um 18 Uhr Gym, eine Stunde", type: "createRoutine", expect: ["frequency": "custom", "preferredTimeHour": 18, "durationMinutes": 60, "weekdays": [1, 4]]),
            .init(text: "Ich will jeden Tag um 7 Uhr 10 Minuten meditieren, leg eine Routine an", type: "createRoutine", expect: ["frequency": "daily", "preferredTimeHour": 7, "durationMinutes": 10]),
            .init(text: "Jeden Dienstag von 18 bis 20 Uhr Fußballtraining", type: "createEvent", expect: ["recurrence": "weekly", "startHour": 18, "endHour": 20]),
            .init(text: "Lea hat am 3. März Geburtstag", type: "createEvent", expect: ["isAnnual": true]),
            .init(text: "Urlaub von morgen bis \(germanDay(5))", type: "createEvent", expect: ["date": iso(1), "endDate": iso(5), "isAllDay": true]),
            .init(text: "Festival vom \(germanDay(20)) bis \(germanDay(22))", type: "createEvent", expect: ["date": iso(20), "endDate": iso(22), "isAllDay": true]),
            .init(text: "Morgen Party von 22 bis 2 Uhr", type: "createEvent", expect: ["date": iso(1), "startHour": 22, "endHour": 2]),
            .init(text: "Friseur morgen halb vier", type: "createEvent", expect: ["date": iso(1), "startHour": 15, "startMinute": 30]),
            .init(text: "Übermorgen Kino mit Tom, 20:15 bis 22:30", type: "createEvent", expect: ["date": iso(2), "startHour": 20, "startMinute": 15, "endHour": 22, "endMinute": 30]),
            .init(text: "Alle zwei Wochen montags 9 Uhr Teamrunde, eine Stunde", type: "createEvent", expect: ["recurrence": "biweekly", "startHour": 9, "endHour": 10]),
            .init(text: "Vorstellungsgespräch morgen um 11", type: "createEvent", expect: ["date": iso(1), "startHour": 11, "prepMinutes": 30]),
            .init(text: "Ich bin total erschöpft heute", type: "startRecoveryDay"),
            .init(text: "Ich gehe um halb elf schlafen und stehe um 6 auf", type: "setSleepWindow", expect: ["bedtimeHour": 22, "bedtimeMinute": 30, "wakeHour": 6]),
            .init(text: "Verschieb die Leseroutine auf 21 Uhr", type: "updateRoutine", expect: ["preferredTimeHour": 21]),
            .init(text: "Lernen lasse ich heute aus", type: "skipRoutine"),
            .init(text: "Paket abholen, das ist wichtig", type: "createTask", expect: ["priority": "high"]),
            .init(text: "Nicht vergessen: Freitag Miete überweisen", type: "createTask"),
            .init(text: "Schreib Lea eine Mail", type: nil),
            .init(text: "Wie wird das Wetter morgen?", type: nil),
            .init(text: "Danke dir", type: nil),
        ]
        var passed = 0
        for c in cases {
            let start = Date()
            var got = "Fehler"
            var ok = false
            do {
                let raw = try await InternalAssistantClient().send(contextJSON: "{}", userMessage: c.text)
                got = raw
                var data: [String: Any]?
                if let a = raw.range(of: "[PROPOSAL_DATA]"), let b = raw.range(of: "[/PROPOSAL_DATA]") {
                    data = try? JSONSerialization.jsonObject(with: Data(raw[a.upperBound..<b.lowerBound].utf8)) as? [String: Any]
                }
                ok = data?["type"] as? String == c.type && c.expect.allSatisfy { (data?[$0.key] as? AnyHashable) == $0.value }
            } catch { got = "\(error)" }
            if ok { passed += 1 }
            print("EVAL \(ok ? "OK  " : "FAIL") \(String(format: "%.1f", Date().timeIntervalSince(start)))s „\(c.text)“\(ok ? "" : " → \(got)")")
            try await Swift.Task.sleep(for: .seconds(4))
        }
        print("EVAL chat: \(passed)/\(cases.count)")
        XCTAssertGreaterThanOrEqual(passed, cases.count - 1)
    }

    /// Second round of alpha feedback. Separate, so that a check costs 7 requests and not 30.
    func testRhythmsKindsAndAmbiguity() async throws {
        try XCTSkipUnless(mode == "1", "set TEST_RUNNER_DONNA_EVAL=1")
        let context = #"{"context_snapshot":{"routine_kinds":["learning","sport"]}}"#
        let cases: [(String, ([String: Any], String) -> Bool)] = [
            ("Neue Routine: jeden zweiten Tag um 21 Uhr 20 Minuten lesen", { o, _ in o["type"] as? String == "createRoutine" && o["intervalDays"] as? Int == 2 && o["preferredTimeHour"] as? Int == 21 }),
            ("Meine Gymroutine lieber alle drei Tage", { o, _ in o["type"] as? String == "updateRoutine" && o["intervalDays"] as? Int == 3 }),
            ("Morgen 18 Uhr Wakeboarden mit Tom", { o, _ in o["type"] as? String == "createEvent" && o["category"] as? String == "sport" }),
            ("Morgen 10 bis 12 Uhr Vorlesung", { o, _ in o["type"] as? String == "createEvent" && o["category"] as? String != "learning" }),
            ("Morgen Campus", { _, raw in raw.hasPrefix("[CLARIFICATION]") && raw.contains("[OPTIONS]") }),
            ("Donnerstag Sportplatz", { _, raw in raw.hasPrefix("[CLARIFICATION]") }),
            ("Morgen um 15 Uhr Zahnarzt", { o, _ in o["type"] as? String == "createEvent" && o["startHour"] as? Int == 15 }),
        ]
        var passed = 0
        for (text, check) in cases {
            let raw = (try? await InternalAssistantClient().send(contextJSON: context, userMessage: text)) ?? "Fehler"
            var data: [String: Any] = [:]
            if let a = raw.range(of: "[PROPOSAL_DATA]"), let b = raw.range(of: "[/PROPOSAL_DATA]") {
                data = (try? JSONSerialization.jsonObject(with: Data(raw[a.upperBound..<b.lowerBound].utf8)) as? [String: Any]) ?? [:]
            }
            let ok = check(data, raw)
            if ok { passed += 1 }
            print("EVAL \(ok ? "OK  " : "FAIL") „\(text)“ → \(raw.replacingOccurrences(of: "\n", with: " "))")
            try await Swift.Task.sleep(for: .seconds(4))
        }
        print("EVAL second round: \(passed)/\(cases.count)")
        XCTAssertGreaterThanOrEqual(passed, cases.count - 1)
    }

    /// Third round: whole answers through the orchestrator, as on the phone (5 requests).
    func testScreenshotSentences() async throws {
        try XCTSkipUnless(mode == "1", "set TEST_RUNNER_DONNA_EVAL=1")
        let schema = Schema([DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self, SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let chat = InteractionOrchestrator(modelContext: container.mainContext, persistsCheckIn: false)
        let friday = DayWords.single(in: "Freitag")!
        var passed = 0
        func check(_ text: String, confirm: Bool = false, _ ok: () -> Bool) async throws {
            await chat.process(userInput: text)
            let good = ok()
            if good { passed += 1 }
            print("EVAL \(good ? "OK  " : "FAIL") „\(text)“ → \(chat.phase) \(chat.currentProposal ?? chat.currentClarification ?? chat.lastAssistantMessage ?? chat.lastError ?? "–")")
            if confirm, chat.phase == .awaitingConsent { chat.confirm() } else if chat.phase == .awaitingConsent { chat.reject() }
            try await Swift.Task.sleep(for: .seconds(4))
        }
        try await check("Freitag 10:50-11:20 Studie", confirm: true) { chat.currentProposal == "Termin „Studie“ am \(DayWords.label(friday)) von 10:50 bis 11:20 Uhr." }
        try await check("Die Studie ist doch im Raum 214 und geht bis 12 Uhr", confirm: true) { chat.pendingProposalJSON?.contains("updateEvent") == true && chat.currentProposal?.contains("\(DayWords.label(friday)) von 10:50 bis 12:00 Uhr") == true }
        try await check("Morgen gym") { chat.phase == .clarifying && chat.currentClarification?.contains("[") == false }
        try await check("Übermorgen 14 Uhr Friseur, eine Stunde") { chat.currentProposal?.contains(DayWords.label(DayWords.single(in: "übermorgen")!)) == true }
        try await check("Samstag in einer Woche Geburtstagsfeier um 19 Uhr") { chat.currentProposal?.contains("Samstag") == true }
        let count = try container.mainContext.fetchCount(FetchDescriptor<CalendarEvent>())
        print("EVAL screenshots: \(passed)/5, Termine: \(count) (soll 1)")
        XCTAssertGreaterThanOrEqual(passed, 4)
        XCTAssertEqual(count, 1)
    }

    func testPlaces() async throws {
        try XCTSkipUnless(mode == "1", "set TEST_RUNNER_DONNA_EVAL=1")
        for (text, place) in [("Morgen 16 Uhr Arzt in der Bahnhofstraße 3 in Hamburg", "Bahnhofstraße 3"), ("Freitag 10:50-11:20 Studie im Raum 214", "Raum 214"), ("Morgen 20 Uhr Kino mit Tom", nil as String?)] {
            let raw = (try? await InternalAssistantClient().send(contextJSON: "{}", userMessage: text)) ?? "Fehler"
            let data = raw.range(of: "[PROPOSAL_DATA]").flatMap { a in raw.range(of: "[/PROPOSAL_DATA]").flatMap { b in
                try? JSONSerialization.jsonObject(with: Data(raw[a.upperBound..<b.lowerBound].utf8)) as? [String: Any] } }
            let found = data?["location"] as? String
            print("EVAL \(data != nil && (place.map { found?.contains($0) == true } ?? (found == nil)) ? "OK  " : "FAIL") „\(text)“ → \(data?["title"] ?? raw), Ort: \(found ?? "–")")
            try await Swift.Task.sleep(for: .seconds(4))
        }
    }

    func testEntryChanges() async throws {
        try XCTSkipUnless(mode != nil, "set TEST_RUNNER_DONNA_EVAL=1")
        // Sentences the rules in EntryChange do not need to cover.
        let start = cal.date(bySettingHour: 10, minute: 0, second: 0, of: cal.date(byAdding: .day, value: 2, to: Date())!)!
        func day(_ n: Int) -> Date { cal.startOfDay(for: cal.date(byAdding: .day, value: n, to: Date())!) }
        let cases: [(String, (EntryChange?) -> Bool)] = [
            ("kannst du das einen Tag vorziehen", { $0?.action == .move && $0?.day == day(1) }),
            ("pack das mal auf den Nachmittag, so gegen vier", { $0?.action == .move && $0?.hour == 16 }),
            ("das brauche ich nicht mehr", { $0?.action == .delete }),
            ("hab ich schon hinter mir", { $0?.action == .complete }),
            ("nenn es lieber Kontrolltermin", { $0?.action == .rename && $0?.title == "Kontrolltermin" }),
            ("zieht sich bis halb zwölf", { $0?.durationMinutes == 90 }),
            ("heute schaffe ich das nicht", { $0?.action == .skip || $0?.action == .other || $0?.action == .move }),
            ("worum ging es da nochmal", { $0 == nil || $0?.action == .other }),
        ]
        var model: AssistantModel = ModelChoice.entryChange
        #if canImport(FoundationModels)
        if mode == "apple" { model = AppleModel() }
        #endif
        var passed = 0
        for (text, check) in cases {
            let begin = Date()
            var result: EntryChange?
            var note = ""
            do {
                let r = EntryChange.request(text: text, kind: .event, start: start, durationMinutes: 60)
                result = EntryChange(answer: try await model.answerObject(r))
            } catch { note = " \(error)" }
            let ok = note.isEmpty && check(result)
            if ok { passed += 1 }
            print("EVAL \(ok ? "OK  " : "FAIL") \(String(format: "%.1f", Date().timeIntervalSince(begin)))s „\(text)“\(ok ? "" : " → \(String(describing: result))\(note)")")
            if mode != "apple" { try await Swift.Task.sleep(for: .seconds(4)) }
        }
        print("EVAL entry changes (\(model.name)): \(passed)/\(cases.count)")
        XCTAssertGreaterThanOrEqual(passed, cases.count - 1)
    }
}
