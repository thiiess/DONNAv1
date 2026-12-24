import SwiftData
import XCTest
@testable import DONNA

@MainActor
final class SkyFindTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let defaults = UserDefaults(suiteName: "SkyFindTests")!
    /// Sunday of ISO week 3, 20:00.
    private let sunday = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 24, hour: 20))!
    private var handler: CommandHandler { CommandHandler(modelContext: context) }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        defaults.removePersistentDomain(forName: "SkyFindTests")
        _ = LearnBoard.shared
        LearnStore.save([])
        DONNAUndoManager.shared.clear()
    }

    /// Day 0 = Monday of week 3; -7 = the Monday before.
    private func day(_ offset: Int, _ hour: Int = 12) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Calendar.current.date(byAdding: .day, value: offset - 6, to: sunday)!)!
    }
    @discardableResult
    private func routine(_ title: String, minutes: Int = 30, done: [Int], missed: [Int], actual: Int? = nil) -> Routine {
        let routine = Routine(title: title, frequency: .daily, durationMinutes: minutes)
        context.insert(routine)
        for (days, status) in [(done, OccurrenceStatus.completed), (missed, .skipped)] {
            for d in days {
                let occ = RoutineOccurrence(routine: routine, scheduledDate: day(d), status: status, completedAt: status == .completed ? day(d) : nil)
                occ.actualMinutes = status == .completed ? actual : nil
                context.insert(occ)
            }
        }
        try? context.save()
        return routine
    }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func state(_ now: Date? = nil) -> SkyReward.State {
        SkyReward.state(occurrences: all(RoutineOccurrence.self), preferences: all(Preference.self), now: now ?? sunday, defaults: defaults)
    }

    // MARK: The goal of a week

    func testTargetsLeaveAReserve() {
        XCTAssertEqual((1...7).map(WeekGoal.target), [1, 2, 2, 3, 4, 4, 5])
    }

    /// The example from the plan: 4 of 5, 1 of 3, 7 of 7.
    func testEveryRoutineCountsTheSame() {
        routine("Lernen", done: [0, 1, 2, 3], missed: [4])
        routine("Sport", done: [0], missed: [2, 4])
        routine("Pflege", done: Array(0...6), missed: [])
        XCTAssertEqual(state().light, 2.5 / 3, accuracy: 0.001)
        XCTAssertNil(state().waiting)
    }

    func testThreeTimesOneSmallRoutineIsNotEnoughBesideOthers() {
        routine("Wasser", minutes: 5, done: Array(0...6), missed: [])
        routine("Lernen", done: [], missed: [0, 1, 2, 3, 4])
        XCTAssertEqual(state().light, 0.5, accuracy: 0.001)
    }

    func testWhatIsMissingCarriesOver() {
        routine("Lernen", done: [-7, -6, 0, 1, 2, 3], missed: [-5, -4, -3, 4])
        let s = state()
        XCTAssertEqual(s.light, 1.5, accuracy: 0.001)
        XCTAssertNotNil(s.waiting)
        XCTAssertEqual(SkyReward.open(s.waiting!, modelContext: context, now: sunday, roll: 0, pick: 0)?.kind.rarity, .common)
        XCTAssertEqual(state().light, 0.5, accuracy: 0.001, "the rest stays for the next one")
        XCTAssertNil(state().waiting)
    }

    func testRecoveryDaysAskForNothing() {
        routine("Lernen", done: [0, 1], missed: [2, 3, 4])
        XCTAssertEqual(state().light, 0.5, accuracy: 0.001)
        for d in 2...4 { _ = handler.execute(.setExplicitPreference(key: CommandHandler.recoveryKeyPrefix + DateFormatter.isoDate.string(from: day(d)), value: "ja")) }
        XCTAssertEqual(state().light, 1, accuracy: 0.001)
    }

    func testLightNeverGoesDown() {
        let r = routine("Lernen", done: [0, 1, 2], missed: [3, 4])
        XCTAssertNil(state(day(6, 15)).waiting)
        XCTAssertEqual(state(day(6, 15)).light, 0.75, accuracy: 0.001, "the running week counts at once")
        XCTAssertEqual(state(day(6, 15)).current, 0.75, accuracy: 0.001)
        SkyReward.settle(modelContext: context, now: sunday, defaults: defaults)
        _ = handler.execute(.deleteRoutine(id: r.id))
        XCTAssertEqual(state(sunday.addingTimeInterval(60 * 86_400)).light, 0.75, accuracy: 0.001)
    }

    func testFullLightOpensDuringTheWeekAndStaysUsed() {
        routine("Lernen", done: [0, 1, 2, 3, 4], missed: [])
        let thursday = day(3, 18)
        let w = try! XCTUnwrap(state(thursday).waiting, "full on Thursday: no waiting for Sunday")
        XCTAssertNotNil(SkyReward.open(w, modelContext: context, now: thursday, roll: 0, pick: 0))
        XCTAssertNil(state(thursday).waiting)
        // A harder week afterwards takes nothing back and gives nothing twice.
        routine("Sport", done: [], missed: [4, 5])
        XCTAssertEqual(state(day(5)).light, 0, accuracy: 0.001)
        XCTAssertNil(state(sunday.addingTimeInterval(86_400)).waiting)
    }

    func testFindsFromBeforeStayAndUseUpOnlyTheirWeek() {
        routine("Lernen", done: [-7, -6, -5, -4, 0, 1, 2, 3], missed: [])
        let old = #"{"week":"2027-W02","kind":"comet","seed":4}"#
        _ = handler.execute(.keepSkyFind(key: SkyReward.keyPrefix + "2027-W02", value: old))
        XCTAssertEqual(SkyReward.finds(modelContext: context).map(\.kind), [.comet])
        XCTAssertEqual(state().light, 1, accuracy: 0.001)
    }

    func testOpenedOnceAndKept() {
        routine("Lernen", done: [0, 1, 2, 3], missed: [])
        let w = state().waiting!
        let first = SkyReward.open(w, modelContext: context, now: sunday, roll: 0.999, pick: 0)
        XCTAssertEqual(first?.kind.rarity, .legendary)
        XCTAssertEqual(SkyReward.open(w, modelContext: context, now: sunday, roll: 0, pick: 0), first, "opening again does not draw again")
        XCTAssertEqual(WidgetBridge.makeSnapshot(modelContext: context, previous: nil, now: sunday).finds?.count, nil, "not in the sky yet")
        XCTAssertEqual(SkyReward.finds(modelContext: context).count, 1)
    }

    // MARK: Finds

    func testNothingTwiceUntilAllAreThere() {
        XCTAssertEqual(SkyFind.chances.reduce(0, +), 100)
        XCTAssertGreaterThanOrEqual(SkyFind.Kind.allCases.count, 60)
        var random = SeededRandom(seed: 3)
        var owned: [SkyFind] = []
        for n in 1...SkyFind.Kind.allCases.count { owned.append(.draw(week: "w\(n)", owned: owned, roll: random.next(), pick: random.next(), seed: n)) }
        XCTAssertEqual(Set(owned.map(\.kind)).count, SkyFind.Kind.allCases.count)
        XCTAssertGreaterThanOrEqual(owned[3].kind.rarity, .rare)
        XCTAssertGreaterThanOrEqual(owned[11].kind.rarity, .epic)
        _ = SkyFind.draw(week: "x", owned: owned, roll: 0.5, pick: 0.5, seed: 1)
        XCTAssertEqual(Set(SkyFind.Kind.allCases.map(\.title)).count, SkyFind.Kind.allCases.count)
    }

    func testFewInTheSkyAllInTheCollection() {
        let finds = SkyFind.Kind.allCases.enumerated().map { SkyFind(week: "w\($0.offset)", kind: $0.element, seed: 1) }
        let shown = SkyLayout.automatic(finds).shown(finds)
        XCTAssertEqual(shown.count, 6)
        XCTAssertEqual(shown.filter { $0.kind.ground != nil }.count, 2)
        XCTAssertEqual(SkyFind.Theme.allCases.map { theme in SkyFind.Kind.allCases.filter { $0.theme == theme }.count }, [14, 13, 15, 6, 13])
        let places = SkyFind.Kind.allCases.compactMap(\.ground)
        XCTAssertEqual(Set(places).count, places.count)
        for place in [SkyLayout.Place.left, .middle, .right] { XCTAssertLessThan(place.point.y + 0.08, Sky.weekTop, "clear of the week's stars") }
    }

    func testTheUserDecidesWhatStandsInTheSky() {
        routine("Lernen", done: [0, 1, 2, 3], missed: [])
        let find = SkyReward.open(state().waiting!, modelContext: context, now: sunday, roll: 0, pick: 0)!
        func shown() -> [SkyFind] { SkyReward.layout(modelContext: context).shown(SkyReward.finds(modelContext: context)) }
        XCTAssertTrue(shown().isEmpty, "only in the collection until chosen")
        var layout = SkyReward.layout(modelContext: context)
        layout.set(find, at: .right)
        SkyReward.save(layout, modelContext: context)
        XCTAssertEqual(shown().map(\.place), [.right])
        layout.set(find, at: .left)
        XCTAssertEqual(layout.weeks.count, 1, "moved, not doubled")
        let other = SkyFind(week: "2027-W04", kind: .comet, seed: 1)
        layout.set(other, at: .left)
        XCTAssertNil(layout.place(of: find), "exchanged")
        layout.set(find, at: .middle)
        layout.set(find, at: .left)
        XCTAssertEqual(layout.place(of: other), .middle, "both stay, places swapped")
        layout.remove(other)
        layout.remove(find)
        SkyReward.save(layout, modelContext: context)
        XCTAssertTrue(shown().isEmpty)
        XCTAssertEqual(SkyReward.finds(modelContext: context).count, 1)
    }

    func testFilesFromBeforeStillOpen() throws {
        let old = ##"{"recent":[],"older":4,"accentHex":"#E8A06A","backgroundHex":"#16120F"}"##
        XCTAssertNil(try JSONDecoder().decode(SkySnapshot.self, from: Data(old.utf8)).finds)
    }

    func testFirstStarAfterAPauseIsAShootingStar() {
        let dates = [-1, 4, 5].map { day($0) }
        let sky = Sky(snapshot: SkySnapshot(recent: dates), at: sunday)
        XCTAssertEqual(sky.week.map(\.isReturn), [false, true, false].suffix(sky.week.count))
    }

    // MARK: Started counts

    func testShorterCountsAndCanBeUndone() {
        let r = routine("Lernen", minutes: 240, done: [], missed: [])
        let occ = RoutineOccurrence(routine: r, scheduledDate: Date().addingTimeInterval(-7200))
        context.insert(occ)
        _ = handler.execute(.completeOccurrence(id: occ.id, minutes: 120))
        XCTAssertEqual(occ.status, .completed)
        XCTAssertEqual(occ.doneMinutes, 120)
        _ = handler.execute(.undo)
        XCTAssertEqual(all(RoutineOccurrence.self).first?.status, .scheduled)
        XCTAssertNil(all(RoutineOccurrence.self).first?.actualMinutes)
    }

    func testCheckedOffWhileLearningKeepsTheRealTime() {
        let r = routine("Lernen", minutes: 240, done: [], missed: [])
        let start = Date().addingTimeInterval(-120 * 60)
        let occ = RoutineOccurrence(routine: r, scheduledDate: start)
        context.insert(occ)
        var s = LearnSession(id: occ.id, title: "Lernen", start: start, end: start.addingTimeInterval(240 * 60))
        s.apply(.pause, at: start.addingTimeInterval(60 * 60))
        s.apply(.resume, at: start.addingTimeInterval(80 * 60))
        LearnStore.save([s])
        _ = handler.execute(.completeOccurrence(id: occ.id))
        XCTAssertEqual(occ.doneMinutes, 100, accuracy: 1)
    }

    func testFinishEndsTheBlock() {
        var s = LearnSession(id: UUID(), title: "Lernen", start: day(0, 15), end: day(0, 19))
        s.apply(.finish, at: day(0, 17))
        XCTAssertFalse(s.isRunning(at: day(0, 18)))
        XCTAssertEqual(s.focusMinutes(until: s.finishedAt!), 120)
        XCTAssertTrue(s.breaks.isEmpty)
        XCTAssertTrue(LearnControl.notifications(for: [s], now: day(0, 17)).isEmpty)
    }

    // MARK: The plan adapts

    private func fit() -> Hint? { PlanFit.hint(modelContext: context, now: sunday, defaults: defaults) }

    func testRealTimeIsOfferedAsPlan() {
        let r = routine("Lernen", minutes: 240, done: [0, 1, 2], missed: [], actual: 120)
        let hint = fit()
        XCTAssertEqual(hint?.text, "„Lernen“ dauert bei dir meist etwa 2 Stunden, geplant sind 4 Stunden. Soll ich künftig 2 Stunden einplanen?")
        XCTAssertEqual(hint?.tab, .routines)
        _ = handler.execute(.postAssistantMessage(content: "?", outputType: .proposal, actionsJSON: HintPayload(kind: .routine, actions: hint!.actions).json, tab: "routines"))
        _ = InteractionOrchestrator(modelContext: context).perform(hint!.actions[0], on: all(ChatMessage.self).last!)
        XCTAssertEqual(r.durationMinutes, 120)
        PlanFit.markAsked(hint!.key, now: sunday, defaults: defaults)
        XCTAssertNil(fit())
    }

    func testMoreAfterThreeGoodWeeksEasierAfterTwoHardOnes() {
        let good = routine("Sport", done: [-14, -12, -7, -5, 0, 2], missed: [-10, -3, 4])
        XCTAssertEqual(fit()?.actions.map(\.label), ["So lassen", "10 Minuten mehr"])
        _ = handler.execute(.deleteRoutine(id: good.id))
        routine("Lesen", done: [-7], missed: [-6, -5, -4, 0, 1, 2, 3])
        XCTAssertTrue(fit()?.key.hasPrefix("fit_easy_") == true)
        XCTAssertEqual(fit()?.actions.last?.label, "So lassen")
    }
}
