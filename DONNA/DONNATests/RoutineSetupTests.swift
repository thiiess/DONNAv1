import XCTest
import SwiftData
import UserNotifications
@testable import DONNA

/// Routines set up by talking, and the question about the time on the evening before.
@MainActor
final class RoutineSetupTests: XCTestCase {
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
        AppRouter.shared.subject = nil
    }
    /// Wednesday, far enough ahead.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let base = cal.date(from: DateComponents(year: 2027, month: 3, day: 10))!
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: day, to: base)!)!
    }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }

    // MARK: Understanding

    func testWishes() {
        XCTAssertEqual(RoutineSetup.wish(in: "Ich möchte ins Gym")?.title, "Gym")
        XCTAssertEqual(RoutineSetup.wish(in: "Ich will öfter lesen")?.title, "Lesen")
        XCTAssertEqual(RoutineSetup.wish(in: "Ich würde gern wieder laufen gehen")?.title, "Laufen")
        let full = RoutineSetup.wish(in: "Ich möchte 3 mal die Woche abends ins Gym, eine Stunde")
        XCTAssertEqual(full?.timesPerWeek, 3)
        XCTAssertEqual(full?.dayPart, .evening)
        XCTAssertEqual(full?.minutes, 60)
        // Appointments, questions and the opposite are something else.
        for text in ["Ich will morgen um 10 ins Gym", "Ich möchte am Freitag um 18 Uhr Fußball spielen", "Ich möchte nicht mehr ins Gym",
                     "Soll ich ins Gym?", "Ich will einen Termin beim Zahnarzt", "Jeden Dienstag von 18 bis 20 Uhr Fußballtraining", "Ich möchte Milch kaufen"] {
            XCTAssertNil(RoutineSetup.wish(in: text), text)
        }
    }

    func testReadingAnswers() {
        func read(_ t: String) -> RoutineWish { var w = RoutineWish(); RoutineSetup.read(t, into: &w); return w }
        XCTAssertEqual(read("montags und donnerstags").weekdays, [2, 5])
        XCTAssertEqual(read("Mo, Mi und Fr").weekdays, [2, 4, 6])
        XCTAssertEqual(read("täglich").weekdays?.count, 7)
        XCTAssertEqual(read("2-mal pro Woche").timesPerWeek, 2)
        XCTAssertEqual(read("mal morgens, mal abends").isFlexible, true)
        XCTAssertNil(read("mal morgens, mal abends").timesPerWeek)
        XCTAssertNil(read("mal so, mal so").weekdays)
        XCTAssertEqual(read("um 18:30").hour, 18)
        XCTAssertEqual(read("anderthalb Stunden").minutes, 90)
    }

    // MARK: The conversation

    private func talk(_ o: InteractionOrchestrator, _ texts: [String]) async { for text in texts { await o.process(userInput: text) } }

    func testGymWithChangingTimes() async {
        let o = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await o.process(userInput: "Ich möchte ins Gym")
        XCTAssertTrue(o.currentClarification?.contains("Wie oft") == true, o.currentClarification ?? "nil")
        XCTAssertTrue(o.quickReplies.contains("2-mal pro Woche"))
        await talk(o, ["2-mal pro Woche", "Mal so, mal so"])
        XCTAssertTrue(o.currentClarification?.contains("Wie lange") == true)
        await o.process(userInput: "1 Stunde")
        XCTAssertEqual(o.phase, .awaitingConsent)
        XCTAssertTrue(all(Routine.self).isEmpty, "nothing without a yes")
        o.confirm()
        let gym = all(Routine.self).first
        XCTAssertEqual(gym?.title, "Gym")
        XCTAssertEqual(gym?.isFlexible, true)
        XCTAssertEqual(gym?.weekdays.count, 2)
        XCTAssertEqual(gym?.durationMinutes, 60)
        XCTAssertEqual(gym?.category, .sport)
        XCTAssertTrue(all(RoutineOccurrence.self).allSatisfy { !NotificationPlanner.hasTime($0) })
        XCTAssertNil(o.routineSetup)
    }

    func testFixedTimeInOneSentence() async {
        let o = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await talk(o, ["Ich möchte jeden Montag und Mittwoch um 18 Uhr laufen gehen", "45 Minuten"])
        XCTAssertEqual(o.phase, .awaitingConsent)
        XCTAssertTrue(o.currentProposal?.contains("Mo, Mi um 18:00") == true, o.currentProposal ?? "nil")
        o.confirm()
        XCTAssertEqual(all(Routine.self).first?.isFlexible, false)
    }

    func testEveningThenAskedTheDayBefore() async {
        let o = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        await talk(o, ["Ich möchte ins Gym", "3", "Abends"])
        XCTAssertTrue(o.quickReplies.contains("Am Vortag fragen"))
        await talk(o, ["Am Vortag fragen", "60"])
        await o.answerProposal("ja")
        XCTAssertEqual(all(Routine.self).first?.dayPart, .evening)
    }

    func testSeveralFromOnboardingAndLeaving() async {
        let o = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        RoutineSetup.defaults.set(["sport", "learning"], forKey: RoutineSetup.wishesKey)
        await o.process(userInput: RoutineSetup.startLabel)
        XCTAssertTrue(o.currentClarification?.contains("Welchen Sport") == true)
        await talk(o, ["Yoga täglich um 7 Uhr", "20 Minuten"])
        o.confirm()
        XCTAssertTrue(o.currentClarification?.contains("regelmäßig lernen") == true, o.currentClarification ?? "nil")
        await o.process(userInput: "Später")
        XCTAssertNil(o.routineSetup)
        XCTAssertEqual(all(Routine.self).count, 1)
        XCTAssertTrue(all(ChatMessage.self).allSatisfy(\.isLocalOnly))
    }

    // MARK: The evening before

    private func flexible(_ day: Int, minutes: Int = 60, part: DayPart? = nil) -> RoutineOccurrence {
        let routine = Routine(title: "Gym", frequency: .custom, durationMinutes: minutes, category: .sport)
        routine.isFlexible = true
        routine.dayPartRaw = part?.rawValue
        context.insert(routine)
        let occ = RoutineOccurrence(routine: routine, scheduledDate: at(day, 0))
        context.insert(occ)
        try? context.save()
        return occ
    }

    func testSlotsFitBetweenAppointments() {
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7)))
        let occ = flexible(1)
        XCTAssertEqual(FlexibleTime.slots(for: occ, modelContext: context, now: at(0, 19)), [at(1, 7, 30), at(1, 13), at(1, 18)])
        context.insert(CalendarEvent(title: "Uni", startTime: at(1, 8), endTime: at(1, 16)))
        context.insert(CalendarEvent(title: "Kino", startTime: at(1, 18, 30), endTime: at(1, 21)))
        try? context.save()
        let slots = FlexibleTime.slots(for: occ, modelContext: context, now: at(0, 19))
        XCTAssertFalse(slots.isEmpty)
        for start in slots {
            let end = start.addingTimeInterval(3600)
            XCTAssertFalse(start < at(1, 16, 15) && end > at(1, 7, 45), "\(start)")
            XCTAssertFalse(start < at(1, 21, 15) && end > at(1, 18, 15), "\(start)")
        }
    }

    func testAskedInTheEveningAndAnswered() {
        let occ = flexible(1, part: .evening)
        XCTAssertNil(OpenQuestion.next(in: [occ], focus: nil, now: at(0, 12)), "not before the evening")
        let evening = OpenQuestion.next(in: [occ], focus: nil, now: at(0, 19))
        XCTAssertEqual(evening?.occurrence.id, occ.id)
        XCTAssertEqual(evening?.kind, .time)
        // A tapped notification asks at any hour, and the day itself asks from the morning on.
        XCTAssertEqual(OpenQuestion.next(in: [occ], focus: occ.id, now: at(0, 12))?.kind, .time)
        XCTAssertEqual(OpenQuestion.next(in: [occ], focus: nil, now: at(1, 8))?.kind, .time)
        _ = handler.execute(.rescheduleOccurrence(id: occ.id, newDate: at(1, 18)))
        XCTAssertNil(OpenQuestion.next(in: [occ], focus: occ.id, now: at(0, 19)))
        XCTAssertEqual(OpenQuestion.next(in: [occ], focus: nil, now: at(1, 20))?.kind, .review)
        _ = handler.execute(.completeOccurrence(id: occ.id))
        XCTAssertNil(OpenQuestion.next(in: [occ], focus: occ.id, now: at(1, 20)))
    }

    func testTappedNotificationOpensItsQuestion() {
        let occ = flexible(1)
        NotificationActionHandler.handle(action: UNNotificationDefaultActionIdentifier, identifier: "flexask_\(occ.id.uuidString)", occurrence: occ.id, task: nil)
        XCTAssertEqual(AppRouter.shared.tab, .routines)
        XCTAssertEqual(AppRouter.shared.focusedOccurrence, occ.id)
        AppRouter.shared.focusedOccurrence = nil
        AppRouter.shared.tab = .donna
    }

    func testNotificationOnTheEveningBeforeWithTimes() {
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7)))
        let occ = flexible(2)
        let plan = NotificationPlanner.plan(modelContext: context, settings: NotificationSettings(), now: at(0, 12))
        let ask = plan.first { $0.id.hasPrefix("flexask_") }
        XCTAssertEqual(ask?.date, at(1, 19))
        XCTAssertEqual(ask?.choices.count, 3)
        XCTAssertFalse(plan.contains { $0.id.hasPrefix("routine_reminder_") }, "no reminder before there is a time")
        NotificationActionHandler.apply(action: "slot_\(Int(at(2, 18).timeIntervalSince1970))", occurrenceID: occ.id, modelContext: context)
        XCTAssertEqual(occ.scheduledDate, at(2, 18))
        // Planned two days ahead (run 3): the next day's plan has the reminder.
        XCTAssertTrue(NotificationPlanner.plan(modelContext: context, settings: NotificationSettings(), now: at(1, 12)).contains { $0.id.hasPrefix("routine_reminder_") })
    }

    func testEditingTheTitleKeepsAChosenTimeAndUndoKeepsTheKind() {
        let occ = flexible(1)
        _ = handler.execute(.rescheduleOccurrence(id: occ.id, newDate: at(1, 18)))
        let id = occ.routine!.id
        _ = handler.execute(.updateRoutine(id: id, title: "Kraft", frequency: .custom, preferredTimeOfDay: nil, durationMinutes: 60, isFlexible: true))
        XCTAssertEqual(occ.scheduledDate, at(1, 18))
        _ = handler.execute(.deleteRoutine(id: id))
        _ = handler.execute(.undo)
        XCTAssertEqual(all(Routine.self).first?.isFlexible, true)
        _ = handler.execute(.updateRoutine(id: id, title: "Kraft", frequency: .custom, preferredTimeOfDay: at(0, 9), durationMinutes: 60))
        XCTAssertEqual(all(Routine.self).first?.isFlexible, false)
    }

    // MARK: Briefing follows the waking time

    func testBriefingTime() {
        let defaults = UserDefaults(suiteName: "BriefingTests")!
        defaults.removePersistentDomain(forName: "BriefingTests")
        func hour() -> Int { NotificationSettings.hourOfBriefing(defaults) }
        BriefingTime.wakeTimeChanged(from: nil, to: at(0, 8), defaults: defaults)
        XCTAssertEqual(hour(), 8)
        BriefingTime.wakeTimeChanged(from: at(0, 8), to: at(0, 6), defaults: defaults)
        XCTAssertEqual(hour(), 6)
        defaults.set(at(0, 14).timeIntervalSinceReferenceDate, forKey: NotificationSettings.briefingTimeKey)
        BriefingTime.wakeTimeChanged(from: at(0, 6), to: at(0, 9), defaults: defaults)
        XCTAssertEqual(hour(), 14, "an own choice stays")
    }
}

private extension NotificationSettings {
    static func hourOfBriefing(_ defaults: UserDefaults) -> Int {
        Calendar.current.component(.hour, from: Date(timeIntervalSinceReferenceDate: defaults.double(forKey: briefingTimeKey)))
    }
}

/// Test classes run in parallel processes, and every process shares `UserDefaults.standard`
/// (the app's own domain). The wishes from onboarding must not be visible to another process.
@MainActor
final class RoutineSetupIsolationTests: XCTestCase {
    func testAnotherProcessCannotChangeTheWishes() {
        let saved = RoutineSetup.defaults.object(forKey: RoutineSetup.wishesKey)
        defer { RoutineSetup.defaults.set(saved, forKey: RoutineSetup.wishesKey) }
        RoutineSetup.defaults.set(["sport", "learning"], forKey: RoutineSetup.wishesKey)
        // What a parallel test process writes: the app's domain, as it sees it.
        let otherProcess = UserDefaults.standard
        let before = otherProcess.object(forKey: RoutineSetup.wishesKey)
        otherProcess.set(["learning"], forKey: RoutineSetup.wishesKey)
        defer { otherProcess.set(before, forKey: RoutineSetup.wishesKey) }
        XCTAssertEqual(RoutineSetup.pendingWishes.map(\.category), [.sport, .learning])
    }
}
