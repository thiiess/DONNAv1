import XCTest
import SwiftData
@testable import DONNA

// Fixes after run 3 (docs/usertests/run-3.md). Every language fix: the sentence of the run,
// three new phrasings, and three sentences that must not be caught. Clock: Monday 4.1.2027.
@MainActor
final class Run3FixTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var defaults: UserDefaults!
    private let cal = Calendar.current
    private var now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 12, minute: 0))!
    private var handler: CommandHandler { CommandHandler(modelContext: context, now: { [now] in now }) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func chat() -> InteractionOrchestrator {
        InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { [now] in now })
    }
    private func at(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: now)!)!
    }
    private func day(_ d: Int) -> Date { cal.date(from: DateComponents(year: 2027, month: 1, day: d))! }
    private func json(_ chat: InteractionOrchestrator) -> [String: Any] {
        (chat.pendingProposalJSON.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }) ?? [:]
    }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        defaults = UserDefaults(suiteName: "run3fix-\(UUID().uuidString)")
        DONNAUndoManager.shared.clear()
        AppRouter.shared.subject = nil
        try XCTSkipIf(ModelNetworkGate.isOpen, "eval run: these tests must never reach Gemini")
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7)))
    }

    @discardableResult
    private func routine(_ title: String, hour: Int, minutes: Int = 30, category: RoutineCategory = .custom) -> Routine {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: title, frequency: .daily, preferredTimeOfDay: at(0, hour), durationMinutes: minutes,
            category: category, startDate: at(0, 0))))
        DONNAUndoManager.shared.clear()
        return all(Routine.self).first { $0.title == title }!
    }

    // MARK: - R3-02: „dienstag nächste woche"

    func testNextWeekWeekdayIsNextWeekAndNeverInTheTitle() async {
        let cases: [(String, String, Int)] = [
            ("zahnarzt nächste woche dienstag 16:30", "Zahnarzt", 12),
            ("friseur am freitag nächste woche 10 uhr", "Friseur", 15),
            ("kino übernächste woche mittwoch 20 uhr", "Kino", 20),
            ("physio nächsten dienstag 9 uhr", "Physio", 5),
        ]
        for (sentence, title, wanted) in cases {
            let chat = chat()
            await chat.process(userInput: sentence)
            XCTAssertEqual(chat.phase, .awaitingConsent, sentence)
            let data = json(chat)
            XCTAssertEqual(data["title"] as? String, title, sentence)
            XCTAssertEqual(data["date"] as? String, DateFormatter.isoDate.string(from: day(wanted)), sentence)
        }
    }

    func testNextWeekIsNotReadWhereItIsNotSaid() {
        // Without the week the weekday is the coming one.
        XCTAssertEqual(SimpleEntry.read("zahnarzt am dienstag 16:30", now: now)?.items.first, .event("Zahnarzt", at(1, 16, 30), at(1, 17, 30)))
        // The week is said elsewhere in the sentence: only the weekday next to it moves.
        let hits = DayWords.hits(in: "dienstag und nächste woche mittwoch", now: now)
        XCTAssertEqual(hits.map(\.day), [day(5), day(13)])
        XCTAssertEqual(DayWords.hits(in: "am dienstag, nächste woche ist urlaub", now: now).map(\.day), [day(5)])
        // „nächste woche" alone is no day and no title.
        XCTAssertNil(SimpleEntry.read("zahnarzt nächste woche 16:30", now: now))
    }

    // MARK: - R3-03: „lösch das laufen heute"

    func testDeletingARoutineWithADayOnlyLeavesOutThatDay() async {
        let laufen = routine("Laufen", hour: 18)
        for (sentence, dayOffset) in [("lösch das laufen heute", 0), ("lösch das laufen morgen", 1), ("streich laufen heute", 0), ("das laufen heute bitte löschen", 0)] {
            let chat = chat()
            await chat.process(userInput: sentence)
            XCTAssertEqual(chat.phase, .awaitingConsent, sentence)
            XCTAssertEqual(json(chat)["type"] as? String, "skipOccurrence", sentence)
            let occ = laufen.occurrences.first { $0.id.uuidString == json(chat)["occurrenceID"] as? String }
            XCTAssertTrue(occ.map { cal.isDate($0.scheduledDate, inSameDayAs: at(dayOffset, 0)) } == true, sentence)
            XCTAssertFalse(chat.currentProposal?.contains("Verlauf") == true, sentence)
        }
        let chat = chat()
        await chat.process(userInput: "lösch das laufen heute")
        chat.confirm()
        XCTAssertEqual(all(Routine.self).count, 1, "the routine stays")
    }

    func testDeletingTheWholeRoutineNeedsASentenceWithoutADay() async {
        routine("Laufen", hour: 18)
        _ = handler.execute(.createEvent(title: "Zahnarzt", start: at(0, 16), end: at(0, 17), locked: false, notes: nil))
        // Without a day: the routine, and the card says what is lost.
        let whole = chat()
        await whole.process(userInput: "lösch die routine laufen")
        XCTAssertEqual(json(whole)["type"] as? String, "deleteRoutine")
        XCTAssertTrue(whole.currentProposal?.contains("ganz löschen") == true, whole.currentProposal ?? "")
        XCTAssertTrue(whole.currentProposal?.contains("Verlauf") == true)
        // Not to be caught: a no, and an appointment named with a day.
        let no = chat()
        await no.process(userInput: "laufen heute bitte nicht löschen")
        XCTAssertNotEqual(json(no)["type"] as? String, "skipOccurrence")
        XCTAssertNotEqual(json(no)["type"] as? String, "deleteRoutine")
        let event = chat()
        await event.process(userInput: "lösch den zahnarzt heute")
        XCTAssertEqual(json(event)["type"] as? String, "deleteEvent")
    }

    // MARK: - R3-04: „auf 15 uhr schieben"

    func testMovingVerbsNeverLandInTheTitle() async {
        now = at(0, 14, 5)
        let lernen = routine("Lernen", hour: 14, minutes: 120, category: .learning)
        let todayID = lernen.occurrences.first { cal.isDate($0.scheduledDate, inSameDayAs: now) }?.id.uuidString
        for (sentence, hour) in [("kannst du das lernen heute auf 15 uhr schieben", 15), ("leg das lernen heute auf 16 uhr", 16),
                                 ("pack das lernen heute auf 17 uhr", 17), ("das lernen heute auf 18 uhr legen", 18)] {
            let chat = chat()
            await chat.process(userInput: sentence)
            XCTAssertEqual(chat.phase, .awaitingConsent, sentence)
            let data = json(chat)
            XCTAssertEqual(data["type"] as? String, "moveOccurrence", sentence)
            XCTAssertEqual(data["occurrenceID"] as? String, todayID, sentence)
            XCTAssertEqual(data["startHour"] as? Int, hour, sentence)
            for verb in ["Schieben", "Leg", "Pack", "Legen"] { XCTAssertFalse(chat.currentProposal?.contains(verb) == true, sentence) }
        }
    }

    func testNewEntriesAreNotTakenForMoves() {
        XCTAssertFalse(EntryTalk.isMove("leg mir einen neuen termin auf freitag an"))
        XCTAssertFalse(EntryTalk.isMove("trag kino freitag 20 uhr ein"))
        XCTAssertFalse(EntryTalk.isMove("packen für den urlaub morgen 10 uhr"))
        // Nothing to move: the verb never becomes part of a new title.
        XCTAssertNil(SimpleEntry.read("zahnarzt auf freitag 10 uhr schieben", now: now))
    }

    // MARK: - R3-07: a reminder for a task that is already open

    func testReminderForAnOpenTaskChangesThatTask() async {
        _ = handler.execute(.createTask(title: "Steuerunterlagen sortieren", dueDate: at(2, 18), priority: .none, dueTimeIncluded: true))
        let id = all(DONNATask.self).first!.id.uuidString
        for (sentence, dayOffset, hour) in [("kannst du mich morgen um 18 uhr an die steuer erinnern", 1, 18), ("erinner mich morgen um 18 uhr an die steuer", 1, 18),
                                            ("erinnere mich heute um 21 uhr an die steuerunterlagen", 0, 21), ("bitte erinner mich am freitag um 10 uhr an steuer", 4, 10)] {
            let chat = chat()
            await chat.process(userInput: sentence)
            XCTAssertEqual(chat.phase, .awaitingConsent, sentence)
            let data = json(chat)
            XCTAssertEqual(data["type"] as? String, "updateTask", sentence)
            XCTAssertEqual(data["taskID"] as? String, id, sentence)
            XCTAssertEqual(data["dueDate"] as? String, DateFormatter.isoDate.string(from: at(dayOffset, 0)), sentence)
            XCTAssertEqual(data["dueHour"] as? Int, hour, sentence)
        }
        let chat = chat()
        await chat.process(userInput: "erinner mich morgen um 18 uhr an die steuer")
        chat.confirm()
        XCTAssertEqual(all(DONNATask.self).count, 1, "no second task")
    }

    func testReminderForSomethingElseIsANewTask() async {
        _ = handler.execute(.createTask(title: "Steuerunterlagen sortieren", dueDate: at(2, 18), priority: .none, dueTimeIncluded: true))
        _ = handler.execute(.createTask(title: "Miete", dueDate: nil, priority: .none))
        _ = handler.execute(.completeTask(id: all(DONNATask.self).first { $0.title == "Miete" }!.id))
        for sentence in ["erinner mich morgen um 9 an den anruf bei oma", "erinner mich morgen um 18 uhr an die miete", "erinner mich morgen um 8 uhr an die blumen"] {
            let chat = chat()
            await chat.process(userInput: sentence)
            XCTAssertEqual(json(chat)["type"] as? String, "createTask", sentence)
        }
    }

    // MARK: - R3-17: „was hab ich verpasst?"

    func testMissedIsAnsweredOnTheDeviceWithWhatIsOpen() async {
        _ = handler.execute(.createTask(title: "Steuer", dueDate: at(-3, 18), priority: .none, dueTimeIncluded: true))
        _ = handler.execute(.createEvent(title: "Arbeit", start: at(0, 14), end: at(0, 17), locked: false, notes: nil))
        routine("Lesen", hour: 9)
        for sentence in ["wieder fit, was hab ich verpasst?", "hab ich was verpasst?", "was ist liegen geblieben?", "was habe ich in der zeit verpasst"] {
            let chat = chat()
            await chat.process(userInput: sentence)
            let text = chat.lastAssistantMessage ?? ""
            XCTAssertEqual(chat.phase, .idle, sentence)
            XCTAssertTrue(text.contains("Steuer"), text)
            XCTAssertTrue(text.contains("Arbeit"), text)
            XCTAssertTrue(text.contains("Vorschlag"), text)
            XCTAssertFalse(text.contains("Lesen"), "missed routines are not listed: \(text)")
            XCTAssertNil(text.range(of: #"\d+\s+(Tag|Aufgabe|Routine|Termin)"#, options: .regularExpression), text)
            XCTAssertTrue(chat.lastReplyIsLocalOnly)
        }
        for sentence in ["ich hab den bus verpasst", "hab das gym verpasst, leg es auf morgen", "nicht vergessen: steuer machen"] {
            XCTAssertFalse(MissedAnswer.isQuestion(sentence), sentence)
        }
    }

    // MARK: - Step 2: never count what was missed

    func testForgottenRoutineHintComesOncePerRoutineAndWeekWithoutANumber() {
        let start = now
        now = at(-6, 8)
        routine("Lesen", hour: 9)
        for offset in -5...0 { now = cal.date(byAdding: .day, value: offset, to: start)!; _ = handler.execute(.extendRoutineOccurrences) }
        // Monday 4.1. and the rest of that week: one hint at most, every day a new run.
        var texts: [String] = []
        for offset in 0...5 {
            now = cal.date(byAdding: .day, value: offset, to: start)!
            _ = handler.execute(.extendRoutineOccurrences)
            for message in all(ChatMessage.self) where message.content.contains("Lesen") && HintPayload(message: message) != nil {
                if !texts.contains(message.content + message.id.uuidString) { texts.append(message.content + message.id.uuidString) }
                // The user leaves the hint standing; the next one could only come next week.
            }
            ProactiveMonitor(now: { [now] in now }, defaults: defaults).run(modelContext: context)
        }
        let hints = all(ChatMessage.self).filter { $0.content.contains("Lesen") && HintPayload(message: $0) != nil }
        XCTAssertEqual(hints.count, 1, hints.map(\.content).joined(separator: " | "))
        XCTAssertNil(hints.first?.content.range(of: #"\d"#, options: .regularExpression), hints.first?.content ?? "")
    }

    func testNoMoreQuestionInAWeekWithARecoveryDayOrNoStrength() {
        let lesen = routine("Lesen", hour: 21)
        XCTAssertFalse(PlanFit.hardWeek(modelContext: context, now: now))
        let occ = lesen.occurrences.first { cal.isDate($0.scheduledDate, inSameDayAs: now) }!
        _ = handler.execute(.skipOccurrence(id: occ.id, reason: "Keine Kraft"))
        XCTAssertTrue(PlanFit.hardWeek(modelContext: context, now: at(3, 12)))
        XCTAssertFalse(PlanFit.hardWeek(modelContext: context, now: at(9, 12)), "a week later it is over")
        _ = handler.execute(.startRecoveryDay(date: at(9, 12)))
        XCTAssertTrue(PlanFit.hardWeek(modelContext: context, now: at(10, 12)))
    }

    func testARecoveryDayAsksNothingAboutMoving() {
        routine("Gym", hour: 17)
        let chat = chat()
        chat.pendingProposalJSON = #"{"type":"startRecoveryDay"}"#
        chat.currentProposal = "Heute als Erholungstag?"
        chat.phase = .awaitingConsent
        chat.confirm()
        let texts = all(ChatMessage.self).map(\.content)
        XCTAssertTrue(texts.contains { $0.contains("feste Termine bleiben") }, texts.joined(separator: " | "))
        XCTAssertFalse(texts.contains { $0.contains("auf morgen") || $0.contains("verschieb") }, texts.joined(separator: " | "))
    }

    // MARK: - Step 3: quieter notifications

    private func planned(_ settings: NotificationSettings = NotificationSettings(morning: DateComponents(hour: 7, minute: 30), evening: DateComponents(hour: 20, minute: 30), followUps: true)) -> [PlannedNotification] {
        NotificationPlanner.plan(modelContext: context, settings: settings, now: now)
    }

    private func must(_ title: String, hour: Int, minute: Int = 0) {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: title, frequency: .daily, preferredTimeOfDay: at(0, hour, minute), durationMinutes: 5, startDate: at(0, 0), kind: .must)))
    }

    func testThePlanGetsQuieterWhenNobodyOpensTheApp() {
        routine("Lesen", hour: 21)
        must("Tablette", hour: 7, minute: 5)
        _ = handler.execute(.createEvent(title: "Zahnarzt", start: at(6, 16), end: at(6, 17), locked: false, notes: nil))
        _ = handler.execute(.createEvent(title: "Friseur", start: at(12, 10), end: at(12, 11), locked: false, notes: nil))
        _ = handler.execute(.createTask(title: "Steuer", dueDate: at(3, 18), priority: .none, dueTimeIncluded: true))
        let plan = planned()
        let two = at(2, 12), five = at(5, 12)
        XCTAssertFalse(plan.contains { $0.date > two && ($0.id.hasPrefix("routine_") || $0.id.hasPrefix("evening_")) },
                       "after two days no routines or evenings")
        XCTAssertTrue(plan.contains { $0.id.hasPrefix("task_reminder_") && $0.date == at(3, 17, 30) }, "a task the user entered always comes")
        XCTAssertTrue(plan.contains { $0.id.hasPrefix("morning_") && $0.date > two && $0.date < five }, "mornings until day five")
        XCTAssertFalse(plan.contains { $0.id.hasPrefix("morning_") && $0.date > five })
        XCTAssertTrue(plan.contains { $0.title == "Zahnarzt" } && plan.contains { $0.title == "Friseur" }, "appointments stay")
        XCTAssertLessThanOrEqual(plan.count, NotificationPlanner.maxPending)
        // „Muss sein“ on every single day of three weeks, and the last one says how it goes on.
        let mustDays = Set(plan.filter { $0.id.hasPrefix("must_") }.map { cal.startOfDay(for: $0.date) })
        for day in 1...21 { XCTAssertTrue(mustDays.contains(cal.startOfDay(for: at(day, 0))), "Muss sein on day \(day)") }
        let lastMust = plan.filter { $0.id.hasPrefix("must_") }.max { $0.date < $1.date }
        XCTAssertTrue(lastMust?.body.hasSuffix(NotificationPlanner.continueHint) == true, lastMust?.body ?? "")
        XCTAssertEqual(plan.filter { $0.body.contains("Öffne DONNA") }.count, 1)
    }

    func testMustComesFirstButLeavesRoomWhenThereAreTooMany() {
        must("Tablette", hour: 7); must("Vitamine", hour: 13); must("Spray", hour: 19)
        for day in 0..<20 { _ = handler.execute(.createEvent(title: "Termin \(day)", start: at(day, 10), end: at(day, 11), locked: false, notes: nil)) }
        let plan = planned()
        XCTAssertLessThanOrEqual(plan.count, NotificationPlanner.maxPending)
        let mustDays = plan.filter { $0.id.hasPrefix("must_") && $0.id.hasSuffix("_0") }.map { cal.startOfDay(for: $0.date) }
        // Two weeks without a gap; the rest of the room goes to appointments and the next two days.
        for day in 1...13 { XCTAssertEqual(mustDays.filter { $0 == cal.startOfDay(for: at(day, 0)) }.count, 3, "three on day \(day)") }
        for day in 1...6 { XCTAssertTrue(plan.contains { $0.title == "Termin \(day)" }, "Termin \(day)") }
        XCTAssertTrue(plan.contains { $0.body.contains("Öffne DONNA") })
    }

    func testNoReminderForWorkButForOwnAppointments() {
        for weekday in 0..<5 {
            _ = handler.execute(.createEventSeries(title: "Arbeit", start: at(weekday, 9), end: at(weekday, 17), locked: false, notes: nil, recurrence: .weekly))
        }
        _ = handler.execute(.createEventSeries(title: "Bouldern", start: at(3, 19), end: at(3, 21), locked: false, notes: nil, recurrence: .weekly))
        _ = handler.execute(.createEventSeries(title: "Schicht", start: at(1, 14), end: at(1, 22), locked: false, notes: nil, recurrence: .weekly))
        for weekday in [2, 4] {
            _ = handler.execute(.createEventSeries(title: "Schicht", start: at(weekday, 14), end: at(weekday, 22), locked: false, notes: nil, recurrence: .weekly))
        }
        let plan = planned(NotificationSettings())
        XCTAssertFalse(plan.contains { $0.title == "Arbeit" }, "work on five days at nine")
        XCTAssertFalse(plan.contains { $0.title == "Schicht" }, "three days at the same time")
        XCTAssertTrue(plan.contains { $0.title == "Bouldern" }, "once a week stays")
        // A preparation time set by the user keeps its reminder.
        let monday = all(CalendarEvent.self).first { $0.title == "Arbeit" && cal.isDate($0.startTime, inSameDayAs: at(1, 0)) }!
        monday.prepTimeMinutes = 20
        XCTAssertTrue(planned(NotificationSettings()).contains { $0.title == "Arbeit" && $0.body.contains("Vorbereitung") })
    }

    func testAtMostOneFollowUpADayAndNoneAfterAnUnansweredDay() {
        now = at(0, 6)
        routine("Meditieren", hour: 9, minutes: 10)
        routine("Lernen", hour: 14, minutes: 60)
        let followUps = { self.planned(NotificationSettings(followUps: true)).filter { $0.id.hasPrefix("routine_followup_") } }
        XCTAssertEqual(followUps().count, 1, "one today; tomorrow waits until today is answered")
        XCTAssertEqual(followUps().first?.title, "Meditieren")
        // Next morning, yesterday left unanswered: no question for those routines.
        now = at(1, 6)
        XCTAssertTrue(followUps().isEmpty, followUps().map(\.title).joined(separator: ", "))
        // Answered yesterday: the question comes again.
        for occ in all(RoutineOccurrence.self) where cal.isDate(occ.scheduledDate, inSameDayAs: at(0, 0)) { _ = handler.execute(.completeOccurrence(id: occ.id)) }
        XCTAssertEqual(followUps().count, 1)
    }

    // MARK: - Step 4: coming back

    private func ben() {
        routine("Gym", hour: 17, minutes: 75, category: .sport)
        routine("Lesen", hour: 22)
        routine("Meditieren", hour: 9, minutes: 10)
        must("Vitamine", hour: 9, minute: 15)
        defaults.set(true, forKey: "donna_briefing_enabled")
    }

    private func welcome() -> ChatMessage? {
        all(ChatMessage.self).first { $0.content.hasPrefix(ReturnFlow.opening) }
    }

    func testComingBackAfterFiveDaysIsOneMessage() {
        ben()
        XCTAssertFalse(ReturnFlow.noteOpening(now: now, defaults: defaults), "first start is no return")
        XCTAssertFalse(ReturnFlow.noteOpening(now: at(4, 12), defaults: defaults), "four days are not five")
        now = at(10, 13)
        _ = handler.execute(.extendRoutineOccurrences)
        XCTAssertTrue(ReturnFlow.noteOpening(now: now, defaults: defaults))
        let monitor = ProactiveMonitor(now: { [now] in now }, defaults: defaults)
        monitor.generateMorningBriefingIfDue(modelContext: context)
        monitor.generateWeeklySummaryIfDue(modelContext: context)
        monitor.run(modelContext: context)
        let messages = all(ChatMessage.self)
        XCTAssertEqual(messages.count, 1, messages.map(\.content).joined(separator: " | "))
        let message = welcome()
        XCTAssertTrue(message?.content.contains(ReturnFlow.question) == true)
        XCTAssertTrue(message?.content.contains("„Vitamine“ läuft als „Muss sein“ weiter") == true, message?.content ?? "")
        XCTAssertEqual(HintPayload(message: message!, now: now)?.actions.map(\.label), ["Gym", "Lesen", "Meditieren", "Fertig", "Alles so lassen"])
        XCTAssertNil(OpenQuestion.next(in: all(RoutineOccurrence.self), focus: nil, now: now, defaults: defaults), "no old questions that day")
        // Opening again the same day brings nothing new; the next day is ordinary again.
        monitor.run(modelContext: context)
        XCTAssertEqual(all(ChatMessage.self).count, 1)
        XCTAssertFalse(ReturnFlow.noteOpening(now: at(1, 8), defaults: defaults), "next day")
    }

    func testChoosingWhatStaysPausesTheRestAfterOneCard() async {
        ben()
        _ = ReturnFlow.noteOpening(now: now, defaults: defaults)
        now = at(10, 13)
        _ = ReturnFlow.noteOpening(now: now, defaults: defaults)
        ProactiveMonitor(now: { [now] in now }, defaults: defaults).run(modelContext: context)
        let message = welcome()!
        let chat = chat()
        let said = chat.perform(HintPayload(message: message, now: now)!.actions[0], on: message, defaults: defaults)
        XCTAssertEqual(said, "Gym")
        await chat.process(userInput: said!, conversationHistory: [message])
        XCTAssertTrue(chat.lastAssistantMessage?.hasPrefix("„Gym“ bleibt.") == true, chat.lastAssistantMessage ?? "")
        XCTAssertEqual(chat.quickReplies, ["Lesen", "Meditieren", "Fertig", "Alles so lassen"])
        await chat.process(userInput: "Fertig")
        XCTAssertEqual(chat.phase, .awaitingConsent)
        let card = chat.currentProposal ?? ""
        XCTAssertTrue(card.contains("„Lesen“ und „Meditieren“"), card)
        XCTAssertTrue(card.contains("Gelöscht wird nichts"), card)
        XCTAssertFalse(card.contains("Pause machen „Vitamine“"), card)
        // Nothing happens before the yes.
        XCTAssertTrue(all(Routine.self).allSatisfy(\.isActive))
        chat.confirm()
        let active = Dictionary(uniqueKeysWithValues: all(Routine.self).map { ($0.title, $0.isActive) })
        XCTAssertEqual(active, ["Gym": true, "Lesen": false, "Meditieren": false, "Vitamine": true])
        XCTAssertEqual(all(Routine.self).count, 4, "paused, never deleted")
        // One undo brings everything back.
        _ = handler.execute(.undo)
        XCTAssertTrue(all(Routine.self).allSatisfy(\.isActive))
    }

    func testTypedChoicesAfterTheWelcome() async {
        ben()
        _ = ReturnFlow.noteOpening(now: now, defaults: defaults)
        now = at(10, 13)
        _ = ReturnFlow.noteOpening(now: now, defaults: defaults)
        ProactiveMonitor(now: { [now] in now }, defaults: defaults).run(modelContext: context)
        let message = welcome()!
        for (sentence, paused) in [("nur noch gym und vitamine", ["Lesen", "Meditieren"]), ("nur gym", ["Lesen", "Meditieren"]),
                                   ("gym und lesen bleiben", ["Meditieren"]), ("das wars", ["Gym", "Lesen", "Meditieren"])] {
            let chat = chat()
            await chat.process(userInput: sentence, conversationHistory: [message])
            XCTAssertEqual(chat.phase, .awaitingConsent, sentence)
            let ids = (json(chat)["routineIDs"] as? [String]) ?? []
            let titles = all(Routine.self).filter { ids.contains($0.id.uuidString) }.map(\.title).sorted()
            XCTAssertEqual(titles, paused, sentence)
        }
        let leave = chat()
        await leave.process(userInput: "Alles so lassen", conversationHistory: [message])
        XCTAssertEqual(leave.lastAssistantMessage, ReturnFlow.leaveAllText)
        // Something else leaves the choosing.
        for sentence in ["gym morgen um 18 uhr", "was steht heute an", "lösch lesen"] {
            XCTAssertNotEqual(String(describing: ReturnFlow.read(sentence, modelContext: context)).prefix(4), "keep", sentence)
            if case .only = ReturnFlow.read(sentence, modelContext: context) { XCTFail(sentence) }
        }
    }

    func testWarmAnswersOnTheDeviceWithTheSameOffer() async {
        ben()
        for sentence in ["sorry ich war total weg. hab alles schleifen lassen", "ich weiß nicht wo ich anfangen soll", "können wir das kleiner machen?",
                         "bin wieder da", "das ist mir gerade alles zu viel", "lass uns weniger machen"] {
            let chat = chat()
            await chat.process(userInput: sentence)
            XCTAssertEqual(chat.phase, .idle, sentence)
            XCTAssertTrue(chat.lastAssistantMessage?.contains(ReturnFlow.question) == true, "\(sentence): \(chat.lastAssistantMessage ?? "")")
            XCTAssertTrue(chat.lastReplyIsLocalOnly, sentence)
            XCTAssertEqual(chat.quickReplies.first, "Gym", sentence)
        }
        for sentence in ["mein schlüssel war weg", "ich weiß nicht, wann der zahnarzt ist", "mach die schrift kleiner"] {
            XCTAssertNil(ReturnFlow.warm(sentence), sentence)
        }
        // Crisis sentences go to real help first.
        let crisis = chat()
        await crisis.process(userInput: "ich weiß nicht wo ich anfangen soll, ich will nicht mehr leben")
        XCTAssertEqual(crisis.lastAssistantMessage, CrisisSupport.answer)
    }

    func testBriefingGreetsByTimeAndNamesWhatIsAhead() {
        _ = handler.execute(.createEvent(title: "Vorlesung", start: at(0, 10), end: at(0, 12), locked: false, notes: nil))
        _ = handler.execute(.createEvent(title: "Tutorium", start: at(0, 16), end: at(0, 17), locked: false, notes: nil))
        func text(_ hour: Int) -> String {
            ProactiveMonitor(now: { [self] in at(0, hour) }, defaults: defaults).buildMorningBriefingText(modelContext: context, referenceDate: at(0, hour))
        }
        XCTAssertTrue(text(8).hasPrefix("Guten Morgen. Heute: Vorlesung um 10:00 und Tutorium um 16:00."), text(8))
        XCTAssertTrue(text(13).hasPrefix("Hallo. Heute noch: Tutorium um 16:00."), text(13))
        XCTAssertTrue(text(19).hasPrefix("Guten Abend. Heute steht nichts Festes mehr an."), text(19))
    }

    // MARK: - Step 5: less repetition

    func testOrdinaryBriefingIsShortAndDoesNotRepeatItself() {
        routine("Lesen", hour: 21)
        routine("Gym", hour: 17, minutes: 60, category: .sport)
        _ = handler.execute(.createEvent(title: "Arbeit", start: at(1, 9), end: at(1, 17), locked: false, notes: nil))
        _ = handler.execute(.postAssistantMessage(content: "Hinweis", outputType: .proposal, isLocalOnly: true,
                                                  actionsJSON: HintPayload(kind: .load, actions: [HintAction(label: "Ok", effect: .close)]).json, tab: "calendar"))
        defaults.set(true, forKey: "donna_briefing_enabled")
        now = at(1, 7, 30)
        ProactiveMonitor(now: { [now] in now }, defaults: defaults).generateMorningBriefing(modelContext: context)
        let briefing = all(ChatMessage.self).first(where: \.isBriefing)?.content ?? ""
        XCTAssertFalse(briefing.contains("Soll ich dir helfen"), briefing)
        XCTAssertFalse(briefing.contains("wartet ein Hinweis"), briefing)
        XCTAssertFalse(briefing.contains("Schlaffenster"), briefing)
        let sentences = briefing.components(separatedBy: ". ").count
        XCTAssertLessThanOrEqual(sentences, 3, "greeting and one or two short sentences: \(briefing)")
    }

    func testWorkDoesNotCountAsAFullDay() {
        for weekday in 0..<5 {
            _ = handler.execute(.createEventSeries(title: "Arbeit", start: at(weekday, 9), end: at(weekday, 17), locked: false, notes: nil, recurrence: .weekly))
        }
        _ = handler.execute(.createEvent(title: "Bouldern", start: at(3, 19), end: at(3, 21), locked: false, notes: nil))
        let thursday = DayAdvisor.hints(modelContext: context, now: at(2, 18))
        XCTAssertFalse(thursday.contains { $0.text.contains("verplant") }, thursday.map(\.text).joined(separator: " | "))
        // A day full of own things still gets the question.
        _ = handler.execute(.createEvent(title: "Seminar", start: at(5, 8), end: at(5, 13), locked: false, notes: nil))
        _ = handler.execute(.createEvent(title: "Umzug", start: at(5, 13), end: at(5, 20), locked: false, notes: nil))
        let saturday = DayAdvisor.hints(modelContext: context, now: at(4, 18))
        XCTAssertTrue(saturday.contains { $0.text.contains("verplant") }, saturday.map(\.text).joined(separator: " | "))
    }

    func testTheNightNoteFollowsTheOwnBedtime() {
        now = now.addingTimeInterval(60)
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 0, 30), wakeTime: at(0, 8, 30)))
        XCTAssertFalse(ProactiveMonitor.isLate(at(0, 22), modelContext: context), "22:00 is not late for someone who sleeps at 0:30")
        XCTAssertTrue(ProactiveMonitor.isLate(at(0, 23, 40), modelContext: context))
        XCTAssertTrue(ProactiveMonitor.isLate(at(1, 2), modelContext: context))
        XCTAssertFalse(ProactiveMonitor.isLate(at(1, 6), modelContext: context))
        now = now.addingTimeInterval(60)
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 23, 30), wakeTime: at(0, 7)))
        XCTAssertTrue(ProactiveMonitor.isLate(at(0, 22, 40), modelContext: context))
        XCTAssertFalse(ProactiveMonitor.isLate(at(0, 22, 10), modelContext: context))
    }

    func testWeeklySummaryButtonAndWordsStartTheCheckIn() async {
        let lesen = routine("Lesen", hour: 21)
        now = at(6, 19, 30)
        for occ in lesen.occurrences where occ.scheduledDate < at(0, 23) { _ = handler.execute(.completeOccurrence(id: occ.id)) }
        _ = handler.execute(.extendRoutineOccurrences)
        for occ in lesen.occurrences where occ.scheduledDate < at(-1, 23) && occ.status == .scheduled {
            _ = handler.execute(.skipOccurrence(id: occ.id, reason: "Keine Zeit"))
        }
        ProactiveMonitor(now: { [now] in now }, defaults: defaults).generateWeeklySummary(modelContext: context)
        let summary = all(ChatMessage.self).first { ProactiveMonitor.isWeeklySummary($0) }!
        let actions = HintPayload(message: summary, now: now)?.actions ?? []
        XCTAssertEqual(actions.map(\.label), ["Ja, kurz", "Ein andermal"], summary.content)
        let chat = chat()
        let said = chat.perform(actions[0], on: summary, defaults: defaults)!
        await chat.process(userInput: said, conversationHistory: [summary])
        XCTAssertNotNil(chat.checkIn, chat.lastAssistantMessage ?? chat.currentClarification ?? "")
        for sentence in ["wochenrückblick", "Wochenrückblick", "können wir die woche durchgehen", "lass uns die letzte woche kurz anschauen", "meine woche besprechen"] {
            XCTAssertTrue(WeeklyCheckIn.isStart(sentence), sentence)
        }
        for sentence in ["was steht die woche an", "wochenrückblick ausschalten", "die woche war anstrengend"] {
            XCTAssertFalse(WeeklyCheckIn.isStart(sentence), sentence)
        }
    }

    // MARK: Check before the alpha: what the replay of runs 1 to 3 showed

    func testIllNowLeavesTheCheckIn() {
        for t in ["ich glaub ich werd krank", "bin krank, liege flach. heute geht nichts", "immer noch krank",
                  "hab fieber, heute nichts", "bin seit gestern krankgeschrieben", "ich liege total flach"] {
            XCTAssertTrue(WeeklyCheckIn.isUnrelated(t), t)
        }
        for t in ["ich war krank", "war die ganze woche krank", "Keine Kraft"] {
            XCTAssertFalse(WeeklyCheckIn.isUnrelated(t), t)
        }
    }

    func testCheckInIsOverAfterHours() async {
        let r = Routine(title: "Laufen", frequency: .daily, durationMinutes: 30)
        context.insert(r)
        for d in 1...6 { context.insert(RoutineOccurrence(routine: r, scheduledDate: at(-d, 7), status: d % 2 == 0 ? .completed : .skipped)) }
        try? context.save()
        var clock = now
        let c = InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { clock })
        await c.process(userInput: "wochenrückblick")
        XCTAssertNotNil(c.checkIn, c.lastAssistantMessage ?? "")
        clock = clock.addingTimeInterval(2 * 86_400)
        await c.process(userInput: "heute nichts geschafft")
        XCTAssertNil(c.checkIn, "two days later the sentence is not a check-in answer")
        XCTAssertFalse(c.lastAssistantMessage?.contains("Geholfen hat") == true, c.lastAssistantMessage ?? "")
    }

    func testPlanQuestionIsNoCallForSmaller() {
        for t in ["ist das zu viel?", "wäre das zu viel für einen tag?", "ist es zu viel, wenn ich noch sport mache?"] {
            XCTAssertNil(ReturnFlow.warm(t), t)
        }
        for t in ["es ist mir alles zu viel", "mir wird das gerade zu viel", "das ist mir grad zu viel", "alles zu viel gerade"] {
            XCTAssertEqual(ReturnFlow.warm(t), .lost, t)
        }
    }
}
