import XCTest
import SwiftData
@testable import DONNA

/// Answering proposals in writing, overlaps on the card, looking ahead, memory on request.
@MainActor
final class AlphaTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private var savedSports: String?
    private var handler: CommandHandler { CommandHandler(modelContext: context) }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
        AppRouter.shared.subject = nil
        savedSports = UserDefaults.standard.string(forKey: CustomSport.key)
        UserDefaults.standard.removeObject(forKey: CustomSport.key)
    }
    override func tearDown() async throws { UserDefaults.standard.set(savedSports, forKey: CustomSport.key) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
    }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func event(_ title: String, _ day: Int, _ from: Int, _ to: Int) {
        context.insert(CalendarEvent(title: title, startTime: at(day, from), endTime: at(day, to)))
    }

    private func open(_ json: [String: Any]) -> InteractionOrchestrator {
        let o = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        o.currentProposal = "?"
        o.pendingProposalJSON = String(decoding: try! JSONSerialization.data(withJSONObject: json), as: UTF8.self)
        o.phase = .awaitingConsent
        return o
    }
    private func friseur(_ hour: Int = 18) -> [String: Any] {
        ["type": "createEvent", "title": "Friseur", "date": DateFormatter.isoDate.string(from: at(1, 0)),
         "startHour": hour, "startMinute": 0, "endHour": hour + 1, "endMinute": 0]
    }

    // MARK: Writing instead of tapping

    func testReading() {
        let start = at(1, 18)
        func read(_ t: String) -> ProposalTalk.Answer { ProposalTalk.read(t, title: "Friseur", start: start) }
        XCTAssertEqual(read("Ja, bitte."), .yes)
        XCTAssertEqual(read("ja"), .yes)
        XCTAssertEqual(read("Nein"), .no)
        XCTAssertEqual(read("lieber 30 Minuten später"), .change(EntryChange(action: .move, shiftMinutes: 30)))
        XCTAssertEqual(read("Lieber um 15 Uhr"), .change(EntryChange(action: .move, hour: 15, minute: 0)))
        XCTAssertEqual(read("eine halbe Stunde länger"), .longer(30))
        XCTAssertEqual(read("20 Minuten kürzer"), .longer(-20))
        // Something new must not silently move the open proposal.
        XCTAssertEqual(read("Zahnarzt morgen um 10"), .somethingElse)
        XCTAssertEqual(read("Trag morgen um 10 Uhr Zahnarzt ein"), .somethingElse)
        XCTAssertEqual(read("kannst du das etwas vorziehen"), .askModel)
    }

    func testLaterThenYes() async {
        let o = open(friseur())
        await o.answerProposal("lieber 30 Minuten später")
        XCTAssertEqual(o.phase, .awaitingConsent)
        XCTAssertTrue(all(CalendarEvent.self).isEmpty, "nothing without a yes")
        await o.answerProposal("eine halbe Stunde länger")
        await o.answerProposal("ja")
        let event = all(CalendarEvent.self).first
        XCTAssertEqual(event?.startTime, at(1, 18, 30))
        XCTAssertEqual(event?.endTime, at(1, 20))
        XCTAssertNil(o.retractable(in: all(ChatMessage.self).sorted { $0.timestamp < $1.timestamp }))
    }

    func testNoAndSomethingElse() async {
        let o = open(friseur())
        await o.answerProposal("Zahnarzt morgen um 10")
        XCTAssertNotNil(o.proposalNote)
        XCTAssertEqual(o.phase, .awaitingConsent)
        await o.answerProposal("nein danke")
        XCTAssertEqual(o.phase, .idle)
        XCTAssertTrue(all(CalendarEvent.self).isEmpty)
    }

    func testPastMidnightKeepsItsLength() async {
        let o = open(friseur(22))
        await o.answerProposal("eine Stunde später")
        await o.answerProposal("eine Stunde länger")
        await o.answerProposal("ja")
        XCTAssertEqual(all(CalendarEvent.self).first?.startTime, at(1, 23))
        XCTAssertEqual(all(CalendarEvent.self).first?.endTime, at(2, 1))
    }

    func testTasksAndRoutines() async {
        let task = open(["type": "createTask", "title": "Milch"])
        await task.answerProposal("morgen um 15 Uhr")
        await task.answerProposal("ok")
        XCTAssertEqual(all(DONNATask.self).first?.dueDate, at(1, 15))
        XCTAssertEqual(all(DONNATask.self).first?.dueTimeIncluded, true)
        let routine = open(["type": "createRoutine", "title": "Lesen", "frequency": "daily", "preferredTimeHour": 20, "preferredTimeMinute": 0, "durationMinutes": 30])
        await routine.answerProposal("eine Stunde früher")
        await routine.answerProposal("passt")
        XCTAssertEqual(all(Routine.self).first?.preferredTimeOfDay.map { cal.component(.hour, from: $0) }, 19)
    }

    // MARK: Overlap on the card

    func testOverlapIsNamedOnceWithAFreeTime() {
        event("Uni", 1, 17, 19)
        event("Kino", 1, 19, 21)
        try? context.save()
        let o = open(friseur())
        XCTAssertTrue(o.proposalWarning?.contains("Uni") == true)
        XCTAssertEqual(o.freeAlternative?.start, at(1, 21))
        o.applyProposalEdit(o.freeAlternative!)
        XCTAssertNil(o.proposalWarning)
        o.confirm()
        XCTAssertEqual(all(ChatMessage.self).last { $0.content.hasPrefix("Erledigt") }?.content, "Erledigt.")
        XCTAssertEqual(all(CalendarEvent.self).first { $0.title == "Friseur" }?.startTime, at(1, 21))
    }

    func testChangingAnExistingEntryStaysLocal() async {
        event("Frauenarzt", 1, 10, 11)
        let id = all(CalendarEvent.self)[0].id
        var json = friseur(10); json["type"] = "updateEvent"; json["eventID"] = id.uuidString; json["title"] = "Frauenarzt"
        let o = open(json)
        await o.answerProposal("lieber um 12 Uhr")
        XCTAssertTrue(all(ChatMessage.self).allSatisfy(\.isLocalOnly))
        XCTAssertNil(o.proposalWarning)
    }

    func testUnsureIsAskedAsAQuestion() {
        let raw = #"{"type":"proposal","text":"Termin Lea morgen.","unsure":true,"proposal":{"type":"createTask","title":"Lea"}}"#
        XCTAssertTrue(InternalAssistantClient.taggedText(fromStructuredJSON: raw)!.contains(#""unsure":true"#))
        let sure = raw.replacingOccurrences(of: "true", with: "false")
        XCTAssertFalse(InternalAssistantClient.taggedText(fromStructuredJSON: sure)!.contains("unsure"))
    }

    func testPushyWordsAreFoundWithoutAModel() {
        XCTAssertTrue(ToneFilter.soundsPushy("Du hast Sport schon wieder ausfallen lassen."))
        XCTAssertFalse(ToneFilter.soundsPushy("Termin „Friseur“ morgen um 15:30 Uhr."))
    }

    // MARK: Looking ahead

    func testLearningTimeBeforeAnExam() {
        event("Klausur Statistik", 9, 10, 12)
        event("Arbeit", 1, 8, 22)
        try? context.save()
        let hint = Preparation.hint(modelContext: context)
        XCTAssertEqual(hint?.kind, .preparation)
        let slots = Preparation.freeSlots(before: at(9, 10), events: all(CalendarEvent.self), modelContext: context, now: Date())
        XCTAssertEqual(slots.count, 3)
        XCTAssertFalse(slots.contains { cal.isDateInTomorrow($0.start) }, "that day is full")
        XCTAssertEqual(Set(slots.map { cal.startOfDay(for: $0.start) }).count, 3)

        _ = handler.execute(.postAssistantMessage(content: hint!.text, outputType: .proposal, isLocalOnly: true,
                                                  actionsJSON: HintPayload(kind: .preparation, actions: hint!.actions).json))
        _ = InteractionOrchestrator(modelContext: context).perform(hint!.actions[0], on: all(ChatMessage.self)[0])
        XCTAssertEqual(all(CalendarEvent.self).filter { $0.title == "Lernen: Klausur Statistik" }.count, 3)
        XCTAssertNil(Preparation.hint(modelContext: context), "asked once, then it is planned")
        _ = handler.execute(.undo)
        XCTAssertEqual(all(CalendarEvent.self).count, 2)
    }

    func testOnlyRealExams() {
        event("Klausurvorbereitung", 5, 10, 12)
        event("TÜV Prüfung", 6, 10, 12)
        XCTAssertNil(Preparation.hint(modelContext: context))
        event("Vorstellungsgespräch Funk", 5, 10, 11)
        XCTAssertEqual(Preparation.hint(modelContext: context)?.actions.first?.label, "Aufgabe anlegen")
    }

    func testLearningHabit() {
        for day in [-2, -5, -9] { event("Lernen Mathe", day, 18, 20) }
        XCTAssertNil(Preparation.learningHabit(modelContext: context))
        event("Lernen Statistik", -12, 18, 19)
        let hint = Preparation.learningHabit(modelContext: context)
        XCTAssertTrue(hint?.text.contains("18 Uhr") == true, hint?.text ?? "nil")
        let o = open((try! JSONSerialization.jsonObject(with: Data(hint!.actions[0].value.utf8))) as! [String: Any])
        o.confirm()
        let routine = all(Routine.self).first
        XCTAssertEqual(routine?.category, .learning)
        XCTAssertEqual(Set(routine?.weekdays ?? []), Set([-2, -5, -9, -12].map { cal.component(.weekday, from: at($0, 12)) }))
    }

    func testRecoveryDayOffersTomorrow() {
        let weekly = Routine(title: "Gym", frequency: .weekly, preferredTimeOfDay: at(0, 23), durationMinutes: 30)
        let daily = Routine(title: "Lesen", frequency: .daily, preferredTimeOfDay: at(0, 23), durationMinutes: 20)
        context.insert(weekly); context.insert(daily)
        context.insert(RoutineOccurrence(routine: weekly, scheduledDate: at(0, 23)))
        for day in 0...1 { context.insert(RoutineOccurrence(routine: daily, scheduledDate: at(day, 23))) }
        try? context.save()
        open(["type": "startRecoveryDay"]).confirm()
        let question = all(ChatMessage.self).first { $0.actionsJSON != nil }
        XCTAssertTrue(question?.content.contains("„Gym“ entfällt") == true, question?.content ?? "nil")
        XCTAssertFalse(question?.content.contains("Lesen") == true, "comes tomorrow anyway")
        _ = InteractionOrchestrator(modelContext: context).perform(HintPayload(message: question!)!.actions[0], on: question!)
        XCTAssertTrue(all(RoutineOccurrence.self).contains { $0.routine?.title == "Gym" && $0.status == .scheduled && cal.isDateInTomorrow($0.scheduledDate) })
    }

    // MARK: Widget, countdown, waking time

    func testDayPlanForTheWidget() throws {
        let now = cal.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: 9))!
        func add(_ title: String, _ from: Double, _ to: Double) { context.insert(CalendarEvent(title: title, startTime: now.addingTimeInterval(from * 3600), endTime: now.addingTimeInterval(to * 3600))) }
        add("Vorbei", -2, -1); add("Läuft", -1, 1); add("Später", 5, 6); add("Morgen", 25, 26); add("Nächste Woche", 170, 171)
        context.insert(DONNATask(title: "Miete", dueDate: cal.startOfDay(for: now)))
        context.insert(DONNATask(title: "Irgendwann"))
        let plan = WidgetBridge.makePlan(modelContext: context, now: now)
        XCTAssertEqual(Set(plan.items.map(\.title)), ["Läuft", "Später", "Morgen", "Miete"])
        XCTAssertEqual(plan.upcoming(on: now, at: now).map(\.title), ["Läuft", "Später"])
        XCTAssertEqual(plan.upcoming(on: now, at: now.addingTimeInterval(2 * 3600)).map(\.title), ["Später"])
        XCTAssertEqual(plan.untimed(on: now).map(\.title), ["Miete"])
        XCTAssertTrue(plan.changes(after: now).contains(now.addingTimeInterval(3600)))
        XCTAssertEqual(LiveActivities.candidates(in: plan, now: now).map(\.title), ["Später"])
        let url = FileManager.default.temporaryDirectory.appending(path: "day-\(UUID()).json")
        try plan.save(to: url)
        XCTAssertEqual(DayPlan.load(from: url), plan)
    }

    func testBriefingWaitsUntilWaking() {
        let window = SleepWindow(date: Date(), bedtime: at(0, 23, 30), wakeTime: at(1, 8))
        func time(_ h: Int) -> Int? { NotificationPlanner.notBeforeWaking(DateComponents(hour: h, minute: 0), window: window).hour }
        XCTAssertEqual(time(7), 8)
        XCTAssertEqual(time(9), 9)
        XCTAssertEqual(NotificationPlanner.notBeforeWaking(DateComponents(hour: 7, minute: 30), window: nil).minute, 30)
    }

    // MARK: Own sports, best weekday, memory

    func testOwnSports() {
        XCTAssertEqual(DayAdvisor.category(of: "Wakeboard mit Tom"), .custom)
        CustomSport.save([CustomSport(name: "Wakeboard", load: .legs), CustomSport(name: "Yoga", load: .light)])
        XCTAssertEqual(DayAdvisor.category(of: "Wakeboard mit Tom"), .sport)
        let noon = cal.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: 9))!
        func add(_ title: String, _ offset: Double) { context.insert(CalendarEvent(title: title, startTime: noon.addingTimeInterval(offset * 3600), endTime: noon.addingTimeInterval((offset + 1) * 3600))) }
        add("Wakeboard", -15); add("Yoga", 3)
        XCTAssertTrue(DayAdvisor.hints(modelContext: context, now: noon).isEmpty)
        add("Beintraining", 5)
        XCTAssertEqual(DayAdvisor.hints(modelContext: context, now: noon).map(\.kind), [.sport])
    }

    func testBestWeekday() {
        for n in 0..<16 {
            let task = DONNATask(title: "T", status: .completed)
            task.completedAt = at(n < 8 ? -7 * (n % 7 + 1) : -n, 10)
            context.insert(task)
        }
        XCTAssertEqual(FocusTime.learnedWeekday(modelContext: context), cal.component(.weekday, from: Date()))
        XCTAssertEqual(cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: FocusTime.nextSlot(modelContext: context)).day, 7)
    }

    func testRemembersOnRequest() async {
        XCTAssertNil(MemoryNote.fact(in: "Merk dir den Termin morgen um 10"))
        let o = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        XCTAssertTrue(o.staysLocal("Merk dir, dass Lea keinen Koriander mag."))
        await o.process(userInput: "Merk dir, dass Lea keinen Koriander mag.")
        XCTAssertEqual(MemoryNote.all(in: context).map(\.text), ["Lea keinen Koriander mag"])
        XCTAssertTrue(o.lastReplyIsLocalOnly)
        XCTAssertEqual(MemoryNote.answer(to: "Was weißt du über Lea?", in: context), "• Lea keinen Koriander mag")
        XCTAssertEqual(MemoryNote.answer(to: "Was weißt du über Tom?", in: context), "Dazu habe ich mir nichts gemerkt.")
    }
}
