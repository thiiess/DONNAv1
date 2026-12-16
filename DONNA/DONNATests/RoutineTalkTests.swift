import XCTest
import SwiftData
@testable import DONNA

/// Second round of alpha feedback: changing instead of doubling, „Gym" is „Sport", „Uni" is unclear.
@MainActor
final class RoutineTalkTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private var handler: CommandHandler { CommandHandler(modelContext: context) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func day(_ n: Int, _ hour: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: 0, second: 0, of: cal.date(byAdding: .day, value: n, to: Date())!)!
    }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
        AppRouter.shared.subject = nil
    }

    @discardableResult
    private func sport(title: String = "Sport", category: RoutineCategory = .sport) -> Routine {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: title, frequency: .daily, preferredTimeOfDay: day(0, 7), durationMinutes: 30, category: category)))
        return all(Routine.self).first { $0.title == title }!
    }
    private func chat() -> InteractionOrchestrator { InteractionOrchestrator(modelContext: context, persistsCheckIn: false) }

    // MARK: Changing

    func testHisSentenceChangesTheRoutine() async {
        let routine = sport()
        let chat = chat()
        let text = "Mach mal Sport jeden 2. Tag, und variabel. Ich gehe manchmal früh und manchmal spät"
        XCTAssertTrue(chat.staysLocal(text))
        await chat.process(userInput: text)
        XCTAssertEqual(chat.phase, .awaitingConsent)
        // Today if its entry is still there, otherwise tomorrow; the card says which.
        let first = cal.startOfDay(for: RoutineScheduler.defaultStart(for: routine))
        XCTAssertEqual(chat.currentProposal, "Routine „Sport“ künftig jeden 2. Tag ab \(DayWords.label(first)), 30 Minuten. Nach der Uhrzeit frage ich dich am Tag davor. Bisher: täglich um 07:00.")
        chat.confirm()
        XCTAssertEqual(all(Routine.self).count, 1)
        XCTAssertEqual(routine.frequencyLabel, "Jeden 2. Tag")
        XCTAssertTrue(routine.isFlexible)
        let days = Set(routine.occurrences.filter { $0.scheduledDate > Date() }.map { cal.dateComponents([.day], from: first, to: cal.startOfDay(for: $0.scheduledDate)).day! })
        XCTAssertTrue(days.isSuperset(of: [2, 4, 6]))
        XCTAssertTrue(days.allSatisfy { $0 % 2 == 0 }, "\(days)")
        XCTAssertTrue(routine.occurrences.filter { $0.scheduledDate > Date() }.allSatisfy { !NotificationPlanner.hasTime($0) })
        _ = handler.execute(.undo)
        XCTAssertEqual(all(Routine.self).first?.frequency, .daily)
        XCTAssertEqual(all(Routine.self).first?.intervalDays, 0)
    }

    func testWhatIsAndIsNotAChange() {
        sport()
        func json(_ t: String) -> [String: Any]? {
            RoutineTalk.change(in: t, modelContext: context).flatMap { try? JSONSerialization.jsonObject(with: Data($0.json.utf8)) as? [String: Any] }
        }
        XCTAssertEqual(json("Sport bitte nur noch montags und donnerstags")?["weekdays"] as? [Int], [1, 4])
        XCTAssertEqual(json("Sport immer um 18 Uhr")?["preferredTimeHour"] as? Int, 18)
        XCTAssertEqual(json("Sport immer um 18 Uhr")?["frequency"] as? String, "daily")
        XCTAssertEqual(json("Ich möchte Sport alle drei Tage machen")?["intervalDays"] as? Int, 3)
        XCTAssertEqual((json("Sport 3-mal pro Woche")?["weekdays"] as? [Int])?.count, 3)
        for text in ["Sport morgen um 18 Uhr", "Ich mache heute keinen Sport", "Neue Routine Sport täglich", "Jeden Dienstag 18-20 Uhr Sport", "Wann ist jeden Tag Sport?", "Yoga jeden 2. Tag"] {
            XCTAssertNil(json(text), text)
        }
    }

    func testSetupWithAnExistingNameBecomesAChangeAndCanStillBeNew() async {
        sport(title: "Gym")
        let chat = chat()
        for text in ["Neue Routine", "Gym", "Jeden 2. Tag", "Mal so, mal so", "1 Stunde"] { await chat.process(userInput: text) }
        XCTAssertTrue(chat.currentProposal?.hasPrefix("Routine „Gym“ künftig jeden 2. Tag ab ") == true, chat.currentProposal ?? "–")
        XCTAssertEqual(chat.alternative?.label, "Lieber zusätzlich")
        chat.useAlternative()
        XCTAssertEqual(chat.phase, .awaitingConsent, "still has to be confirmed")
        XCTAssertEqual(chat.alternative?.label, "Stattdessen „Gym“ ändern")
        chat.confirm()
        XCTAssertEqual(all(Routine.self).count, 2)
        // Two with the same name are pointed out, with a way to keep one.
        let hint = Activities.duplicateHint(modelContext: context)
        XCTAssertEqual(hint?.actions.first?.label, "Nur die neue")
    }

    func testRhythmsThatDoNotExistAreNotDaily() {
        XCTAssertFalse(RoutineSetup.hasRhythm(["frequency": "biweekly"]))
        XCTAssertFalse(RoutineSetup.hasRhythm(["frequency": "custom"]))
        XCTAssertTrue(RoutineSetup.hasRhythm(["frequency": "custom", "intervalDays": 2]))
        XCTAssertTrue(RoutineSetup.hasRhythm(["frequency": "daily"]))
    }

    func testRhythmCanBeEditedOnTheCard() {
        var draft = ProposalDraft(json: #"{"type":"createRoutine","title":"Lesen","frequency":"daily","durationMinutes":20,"preferredTimeHour":20,"preferredTimeMinute":0}"#)!
        XCTAssertEqual(draft.summary, "Routine „Lesen“ täglich um 20:00 Uhr, 20 Minuten.")
        draft.rhythm = .everyOther
        XCTAssertTrue(draft.json()!.contains("\"intervalDays\":2"))
        XCTAssertTrue(draft.summary.contains("jeden 2. Tag"), draft.summary)
        draft.rhythm = .custom
        draft.days = [2, 1]
        XCTAssertTrue(draft.json()!.contains("\"weekdays\":[1,7]"))
        XCTAssertFalse(draft.json()!.contains("intervalDays"))
        XCTAssertTrue(draft.summary.contains("Mo, So"), draft.summary)
    }

    // MARK: Gym is sport

    func testActivitiesBelongToTheGeneralRoutine() {
        let routine = sport()
        for title in ["Gym", "Fußball mit Tom", "Padel", "Joggen", "Sport"] {
            XCTAssertTrue(Activities.covers(routine, title: title, category: DayAdvisor.category(of: title)), title)
        }
        for title in ["Zahnarzt", "Kino", "Transport abholen"] {
            XCTAssertFalse(Activities.covers(routine, title: title, category: DayAdvisor.category(of: title)), title)
        }
        XCTAssertTrue(Activities.covers(routine, title: "Wakeboarden", category: .sport), "the model knew")
        let yoga = sport(title: "Yoga")
        XCTAssertFalse(Activities.covers(yoga, title: "Gym", category: .sport), "a specific routine is only itself")
    }

    func testAppointmentCountsAsRoutineForThatDay() {
        let routine = sport()
        _ = handler.execute(.createEvent(title: "Gym", start: day(1, 21), end: day(1, 22), locked: false, notes: nil, isAnnual: false))
        let hint = Activities.hint(modelContext: context)!
        XCTAssertEqual(hint.text, "Morgen stehen „Gym“ und deine Routine „Sport“ im Plan. Ist das dasselbe?")
        _ = handler.execute(.postAssistantMessage(content: hint.text, outputType: .proposal, isLocalOnly: true, actionsJSON: HintPayload(kind: hint.kind, actions: hint.actions).json))
        _ = chat().perform(hint.actions[0], on: all(ChatMessage.self)[0])
        XCTAssertTrue(all(CalendarEvent.self).isEmpty)
        let occ = routine.occurrences.first { cal.isDate($0.scheduledDate, inSameDayAs: day(1)) }!
        XCTAssertEqual(occ.title, "Gym")
        XCTAssertEqual(occ.minutes, 60)
        XCTAssertEqual(occ.scheduledDate, day(1, 21))
        // A later change of the routine leaves it alone.
        _ = handler.execute(.updateRoutine(id: routine.id, title: "Sport", frequency: .daily, preferredTimeOfDay: day(0, 9)))
        XCTAssertEqual(occ.scheduledDate, day(1, 21))
        _ = handler.execute(.undo)
    }

    func testCardOffersToCountAsRoutine() {
        let routine = sport()
        let chat = chat()
        chat.pendingProposalJSON = #"{"type":"createEvent","title":"Wakeboarden","category":"sport","date":"\#(DateFormatter.isoDate.string(from: day(1)))","startHour":18,"startMinute":0,"endHour":19,"endMinute":30,"recurrence":"none"}"#
        chat.currentProposal = "Termin"
        chat.phase = .awaitingConsent
        XCTAssertEqual(chat.alternative?.label, "Zählt als „Sport“")
        chat.useAlternative()
        XCTAssertEqual(chat.phase, .idle)
        XCTAssertTrue(all(CalendarEvent.self).isEmpty)
        let occ = routine.occurrences.first { cal.isDate($0.scheduledDate, inSameDayAs: day(1)) }!
        XCTAssertEqual(occ.title, "Wakeboarden")
        XCTAssertEqual(occ.minutes, 90)
        XCTAssertEqual(cal.component(.hour, from: occ.scheduledDate), 18)
    }

    func testCountingCanBeUndoneAndDeclined() {
        let routine = sport()
        _ = handler.execute(.createEvent(title: "Gym", start: day(1, 21), end: day(1, 22), locked: false, notes: nil, isAnnual: false))
        let event = all(CalendarEvent.self)[0]
        let occ = Activities.occurrence(title: "Gym", category: .sport, on: day(1, 21), modelContext: context)!
        _ = handler.execute(.countAsRoutine(occurrenceID: occ.id, eventID: event.id, title: "Gym", start: day(1, 21), minutes: 60))
        _ = handler.execute(.undo)
        XCTAssertEqual(all(CalendarEvent.self).first?.title, "Gym")
        let back = routine.occurrences.first { cal.isDate($0.scheduledDate, inSameDayAs: day(1)) }!
        XCTAssertEqual(back.title, "Sport")
        XCTAssertEqual(back.scheduledDate, day(1, 7))
        _ = handler.execute(.setExplicitPreference(key: Activities.separatePrefix + "gym", value: "ja"))
        XCTAssertNil(Activities.hint(modelContext: context))
    }

    // MARK: Unclear places

    func testUniIsAskedAboutOnlyWhenItMatters() async {
        XCTAssertNil(Ambiguity.question(in: "Morgen Uni", modelContext: context))
        sport(title: "Lernen", category: .learning)
        for text in ["Morgen Uni", "ich gehe morgen in die Uni", "Freitag von 10 bis 14 Uhr Bib"] {
            XCTAssertNotNil(Ambiguity.question(in: text, modelContext: context), text)
        }
        for text in ["Morgen Vorlesung in der Uni", "Uni Klausur morgen", "Wann ist morgen Uni?", "Zahnarzt morgen"] {
            XCTAssertNil(Ambiguity.question(in: text, modelContext: context), text)
        }
        let chat = chat()
        await chat.process(userInput: "Morgen Uni")
        XCTAssertEqual(chat.phase, .clarifying)
        XCTAssertEqual(chat.quickReplies, ["Lernen", "Veranstaltung"])
    }

    func testInventedTimesAreNoticed() {
        let event: [String: Any] = ["type": "createEvent", "title": "Sportplatz", "startHour": 18]
        XCTAssertTrue(Ambiguity.isTimeInvented(event, said: ["Donnerstag Sportplatz"]))
        for said in [["Friseur morgen", "15:30"], ["Friseur morgen um halb vier"], ["Abendessen mit Tom"], ["Treffen gegen acht"]] {
            XCTAssertFalse(Ambiguity.isTimeInvented(event, said: said), "\(said)")
        }
        XCTAssertFalse(Ambiguity.isTimeInvented(["type": "createEvent", "isAllDay": true], said: ["Samstag Oma"]))
        XCTAssertFalse(Ambiguity.isTimeInvented(["type": "createTask"], said: ["Milch kaufen"]))
    }

    func testModelOptionsBecomeAnswers() throws {
        let tagged = InternalAssistantClient.taggedText(fromStructuredJSON: #"{"type":"clarification","text":"Was meinst du?","unsure":false,"options":["Lernen","Veranstaltung"],"proposal":null}"#)!
        let parsed = try ResponseParser().parse(tagged)
        XCTAssertEqual(parsed.content, "Was meinst du?")
        XCTAssertEqual(parsed.options, ["Lernen", "Veranstaltung"])
    }

    // MARK: Composer

    func testReturnSendsAndPastingDoesNot() {
        XCTAssertEqual(ChatView.textBeforeReturn(old: "Hallo", new: "Hallo\n"), "Hallo")
        XCTAssertEqual(ChatView.textBeforeReturn(old: "Sprot", new: "Sport\n"), "Sport")
        XCTAssertEqual(ChatView.textBeforeReturn(old: "Hallo", new: "Hal\nlo"), "Hallo")
        XCTAssertNil(ChatView.textBeforeReturn(old: "Hallo", new: "Hallo Welt"))
        XCTAssertNil(ChatView.textBeforeReturn(old: "", new: "Erste Zeile\nZweite Zeile"))
        XCTAssertNil(ChatView.textBeforeReturn(old: "a\n", new: "a"))
    }
}
