import SwiftData
import XCTest
@testable import DONNA

@MainActor
final class RoutineKindTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private var handler: CommandHandler { CommandHandler(modelContext: context) }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
    }

    private func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
    }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func occs(_ title: String) -> [RoutineOccurrence] { all(RoutineOccurrence.self).filter { $0.title == title }.sorted { $0.scheduledDate < $1.scheduledDate } }
    private func open(_ title: String) -> [RoutineOccurrence] { occs(title).filter { $0.status == .scheduled } }
    @discardableResult
    private func add(_ title: String, _ kind: RoutineKind, time: Date? = nil, extra: [Int] = [], interval: Int = 0, start: Date? = nil) -> Routine {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: title, frequency: kind == .due ? .custom : .daily, preferredTimeOfDay: time, durationMinutes: 5,
                                                                        intervalDays: interval, startDate: start, kind: kind, extraTimes: extra)))
        return all(Routine.self).first { $0.title == title }!
    }
    private func plan(_ now: Date) -> [PlannedNotification] { NotificationPlanner.plan(modelContext: context, settings: .init(followUps: true), now: now) }

    func testKindsAreSuggestedByTitle() {
        for title in ["Kreatin", "Vitamin D3", "Zähne putzen", "Katze füttern", "Müll rausbringen", "Pille"] { XCTAssertEqual(RoutineKind.suggested(for: title), .must, title) }
        for title in ["Pflanzen gießen", "Bettwäsche wechseln", "Filter reinigen", "Bad putzen"] { XCTAssertEqual(RoutineKind.suggested(for: title), .due, title) }
        for title in ["Sport", "Lernen", "Lesen", "Spanisch", "Meditieren", "Spillern"] { XCTAssertEqual(RoutineKind.suggested(for: title), .build, title) }
        XCTAssertEqual(RoutineKind.resolve(["title": "Pflanzen gießen", "frequency": "daily"]), .build, "no distance in days")
        XCTAssertEqual(RoutineKind.resolve(["title": "Pflanzen gießen", "frequency": "weekly"]), .due)
    }

    // MARK: Muss sein

    func testSameTimeIsOneNotificationWithTwoRepeats() {
        add("Vitamin D3", .must, time: at(0, 8)); add("Kreatin", .must, time: at(0, 8))
        let now = at(1, 6)
        let day = plan(now).filter { $0.date < at(2) }
        XCTAssertEqual(day.map { DayPlan.clock($0.date) }, ["08:00", "08:30", "10:00"])
        XCTAssertEqual(day.first?.title, "Morgens")
        XCTAssertEqual(day.first?.body, "Kreatin und Vitamin D3")
        XCTAssertEqual(day.first?.group.count, 2)
        // One of them done: only the other one is asked about.
        _ = handler.execute(.completeOccurrence(id: occs("Kreatin").first { cal.isDate($0.scheduledDate, inSameDayAs: now) }!.id))
        XCTAssertEqual(plan(now).first?.title, "Vitamin D3")
    }

    func testAllAtOnceAndUndo() {
        add("Vitamin D3", .must, time: at(0, 8)); add("Kreatin", .must, time: at(0, 8))
        let ids = [open("Kreatin")[0].id, open("Vitamin D3")[0].id]
        _ = handler.execute(.completeOccurrences(ids: ids))
        XCTAssertEqual(all(RoutineOccurrence.self).filter { $0.status == .completed }.count, 2)
        XCTAssertNotNil(occs("Kreatin")[0].completedAt)
        _ = handler.execute(.undo)
        XCTAssertEqual(all(RoutineOccurrence.self).filter { $0.status == .completed }.count, 0)
    }

    func testMissedIsOverTheNextDay() {
        let r = add("Kreatin", .must, time: at(0, 8))
        context.insert(RoutineOccurrence(routine: r, scheduledDate: at(-1, 8)))
        XCTAssertNil(OpenQuestion.next(in: all(RoutineOccurrence.self), focus: nil), "never „Wie lief es?“")
        _ = handler.execute(.extendRoutineOccurrences)
        XCTAssertEqual(occs("Kreatin").first?.status, .skipped)
        XCTAssertTrue(MustCard.items(in: all(RoutineOccurrence.self), now: at(1, 9)).count == 1)
        XCTAssertTrue(MustCard.items(in: all(RoutineOccurrence.self), now: at(1, 7)).isEmpty, "not before its time")
    }

    func testSeveralTimesADay() {
        let r = add("Zähne putzen", .must, time: at(0, 7), extra: [22 * 60])
        XCTAssertEqual(r.timeLabel, "07:00, 22:00")
        let tomorrow = open("Zähne putzen").filter { cal.isDate($0.scheduledDate, inSameDayAs: at(1)) }
        XCTAssertEqual(tomorrow.map { DayPlan.clock($0.scheduledDate) }, ["07:00", "22:00"])
        _ = handler.execute(.completeOccurrence(id: tomorrow[1].id))
        XCTAssertEqual(tomorrow[0].status, .scheduled, "the evening does not settle the morning")
        // Other times: what is ahead is planned anew, what is done stays.
        _ = handler.execute(.updateRoutine(id: r.id, title: r.title, frequency: .daily, preferredTimeOfDay: at(0, 6), extraTimes: [12 * 60]))
        XCTAssertEqual(open("Zähne putzen").filter { cal.isDate($0.scheduledDate, inSameDayAs: at(2)) }.map { DayPlan.clock($0.scheduledDate) }, ["06:00", "12:00"])
        XCTAssertEqual(occs("Zähne putzen").filter { $0.status == .completed }.count, 1)
        _ = handler.execute(.undo)
        XCTAssertEqual(open("Zähne putzen").filter { cal.isDate($0.scheduledDate, inSameDayAs: at(2)) }.map { DayPlan.clock($0.scheduledDate) }, ["07:00", "22:00"])
    }

    func testRecoveryDayLeavesItAlone() {
        add("Kreatin", .must, time: at(0, 8)); add("Sport", .build, time: at(0, 18))
        _ = handler.execute(.startRecoveryDay(date: at(1, 12)))
        func tomorrow(_ t: String) -> OccurrenceStatus? { occs(t).first { cal.isDate($0.scheduledDate, inSameDayAs: at(1)) }?.status }
        XCTAssertEqual(tomorrow("Kreatin"), .scheduled)
        XCTAssertEqual(tomorrow("Sport"), .skipped)
    }

    func testAllOfItCountsAsOneForTheLight() {
        let week = SkyReward.iso.dateInterval(of: .weekOfYear, for: at(-14))!
        func routine(_ title: String, _ kind: RoutineKind, done: Int) {
            let r = Routine(title: title, frequency: .daily, durationMinutes: 5)
            r.kindRaw = kind.rawValue
            context.insert(r)
            for d in 0..<7 {
                let date = cal.date(byAdding: .day, value: d, to: week.start)!.addingTimeInterval(8 * 3600)
                context.insert(RoutineOccurrence(routine: r, scheduledDate: date, status: d < done ? .completed : .skipped, completedAt: d < done ? date : nil))
            }
        }
        routine("Kreatin", .must, done: 7); routine("Vitamin D3", .must, done: 5); routine("Lernen", .build, done: 5); routine("Blumen", .due, done: 0)
        let goals = WeekGoal.goals(in: all(RoutineOccurrence.self), week: week)
        XCTAssertEqual(goals.map(\.title), ["Lernen", "Was sein muss"])
        XCTAssertEqual(goals[1].share, 12.0 / 14, accuracy: 0.001)
        XCTAssertEqual([goals[1].done, goals[1].target], [5, 7])
        XCTAssertEqual(WeekGoal.share(goals)!, (1 + 12.0 / 14) / 2, accuracy: 0.001)
    }

    // MARK: Wenn fällig

    func testNextTimeCountsFromTheLast() {
        let r = add("Pflanzen gießen", .due, interval: 7, start: at(0))
        XCTAssertEqual(open("Pflanzen gießen").count, 1)
        // Open since three days, watered today: the next one is a week from today.
        open("Pflanzen gießen")[0].scheduledDate = cal.startOfDay(for: at(-3))
        XCTAssertTrue(open("Pflanzen gießen")[0].isOverdue)
        _ = handler.execute(.extendRoutineOccurrences)
        XCTAssertEqual(open("Pflanzen gießen").map(\.scheduledDate), [cal.startOfDay(for: at(-3))], "stays open")
        _ = handler.execute(.completeOccurrence(id: open("Pflanzen gießen")[0].id))
        XCTAssertEqual(open("Pflanzen gießen").map(\.scheduledDate), [cal.startOfDay(for: at(7))])
        _ = handler.execute(.undo)
        XCTAssertEqual(open("Pflanzen gießen").map(\.scheduledDate), [cal.startOfDay(for: at(-3))], "back to the open one only")
        _ = handler.execute(.skipOccurrence(id: open("Pflanzen gießen")[0].id, reason: nil))
        XCTAssertEqual(open("Pflanzen gießen").map(\.scheduledDate), [cal.startOfDay(for: at(7))])
        _ = handler.execute(.updateRoutine(id: r.id, title: r.title, frequency: .custom, preferredTimeOfDay: nil, intervalDays: 14, startDate: at(2)))
        XCTAssertEqual(open("Pflanzen gießen").map(\.scheduledDate), [cal.startOfDay(for: at(2))])
        XCTAssertEqual(r.frequencyLabel, "Alle 14 Tage ab dem letzten Mal")
    }

    func testDueAsksOnceADayAndCanWait() {
        add("Pflanzen gießen", .due, interval: 7, start: at(1))
        let now = at(0, 12)
        XCTAssertEqual(plan(now).prefix(2).map { cal.isDate($0.date, inSameDayAs: at(1)) }, [true, false])
        XCTAssertEqual(plan(now).first?.body, "Wäre heute dran. Morgen ist auch in Ordnung.")
        let occ = open("Pflanzen gießen")[0]
        NotificationActionHandler.apply(action: NotificationActionHandler.tomorrowAction, occurrenceID: occ.id, modelContext: context)
        XCTAssertEqual(open("Pflanzen gießen").map(\.scheduledDate), [cal.startOfDay(for: at(1))])
    }

    // MARK: Changing the kind

    func testOldRoutineIsAskedAboutAndChanges() {
        let defaults = UserDefaults(suiteName: "RoutineKindTests")!
        defaults.removePersistentDomain(forName: "RoutineKindTests")
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Kreatin", frequency: .daily, preferredTimeOfDay: at(0, 8), durationMinutes: 5)))
        let hint = PlanFit.hint(modelContext: context, defaults: defaults)!
        XCTAssertEqual(hint.actions.first?.label, "Ja, „Muss sein“")
        _ = handler.execute(.postAssistantMessage(content: "?", outputType: .proposal, actionsJSON: HintPayload(kind: .routine, actions: hint.actions).json, tab: "routines"))
        _ = InteractionOrchestrator(modelContext: context).perform(hint.actions[0], on: all(ChatMessage.self).last!)
        let r = all(Routine.self)[0]
        XCTAssertEqual(r.kind, .must)
        XCTAssertEqual(Set(open("Kreatin").map { DayPlan.clock($0.scheduledDate) }), ["08:00"])
        XCTAssertNil(PlanFit.hint(modelContext: context, defaults: defaults))
    }

    func testProposalSaysWhatKindItIs() {
        let must = ProposalDraft(json: #"{"type":"createRoutine","title":"Kreatin","frequency":"daily","durationMinutes":5,"preferredTimeHour":8,"preferredTimeMinute":0}"#)
        XCTAssertEqual(must?.summary, "Routine „Kreatin“ täglich um 08:00 Uhr. Das ist etwas, das sein muss: Ich erinnere bis zu dreimal.")
        let build = ProposalDraft(json: #"{"type":"createRoutine","title":"Lesen","frequency":"daily","durationMinutes":20,"preferredTimeHour":21,"preferredTimeMinute":0}"#)
        XCTAssertEqual(build?.summary, "Routine „Lesen“ täglich um 21:00 Uhr, 20 Minuten.")
    }
}
