import SwiftData
import XCTest
@testable import DONNA

/// A find collected during the week starts a new section: the stars per routine start at zero,
/// and what comes after the find adds light for the next one at once.
@MainActor
final class SkySectionTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let defaults = UserDefaults(suiteName: "SkySectionTests")!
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
        defaults.removePersistentDomain(forName: "SkySectionTests")
        DONNAUndoManager.shared.clear()
    }

    /// Day 0 = Monday of week 3; -7 = the Monday before, 7 = the Monday after.
    private func day(_ offset: Int, _ hour: Int = 12) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Calendar.current.date(byAdding: .day, value: offset - 6, to: sunday)!)!
    }

    /// One occurrence per day in `days`; those in `done` are completed at noon of their day.
    @discardableResult
    private func routine(_ title: String, days: ClosedRange<Int>, done: [Int], kind: RoutineKind = .build) -> Routine {
        let routine = Routine(title: title, frequency: .daily, durationMinutes: 30)
        if kind != .build { routine.kindRaw = kind.rawValue }
        context.insert(routine)
        for d in days {
            let finished = done.contains(d)
            context.insert(RoutineOccurrence(routine: routine, scheduledDate: day(d), status: finished ? .completed : .scheduled, completedAt: finished ? day(d) : nil))
        }
        try? context.save()
        return routine
    }

    private func occurrence(_ routine: Routine, _ d: Int) -> RoutineOccurrence {
        routine.occurrences.first { Calendar.current.isDate($0.scheduledDate, inSameDayAs: day(d)) }!
    }
    /// Checked off at a given moment (the handler would use the real clock).
    private func complete(_ routine: Routine, _ d: Int, at moment: Date) {
        let occ = occurrence(routine, d)
        occ.status = .completed
        occ.completedAt = moment
        try? context.save()
    }

    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func state(_ now: Date) -> SkyReward.State {
        SkyReward.state(occurrences: all(RoutineOccurrence.self), preferences: all(Preference.self), now: now, defaults: defaults)
    }
    @discardableResult
    private func collect(_ now: Date) throws -> SkyFind {
        let waiting = try XCTUnwrap(state(now).waiting, "the light should be full")
        return try XCTUnwrap(SkyReward.open(waiting, modelContext: context, now: now, roll: 0, pick: 0))
    }
    private func stars(_ now: Date) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: state(now).goals.map { ($0.title, $0.done) })
    }

    // MARK: The light keeps growing after a find

    func testFindOnFridayThenTwoMoreRoutines() throws {
        let lernen = routine("Lernen", days: 0...6, done: [0, 1, 2, 3, 4])
        XCTAssertEqual(stars(day(4, 13)), ["Lernen": 5])
        try collect(day(4, 13))
        XCTAssertEqual(stars(day(4, 14)), ["Lernen": 0], "the stars start again after the find")
        XCTAssertEqual(state(day(4, 14)).light, 0, accuracy: 0.001)
        XCTAssertEqual(state(day(4, 14)).goals.first?.target, 5, "the target stays")

        complete(lernen, 5, at: day(5))
        XCTAssertEqual(stars(day(5, 13)), ["Lernen": 1])
        XCTAssertEqual(state(day(5, 13)).light, 0.2, accuracy: 0.001)
        complete(lernen, 6, at: day(6))
        XCTAssertEqual(stars(day(6, 13)), ["Lernen": 2])
        XCTAssertEqual(state(day(6, 13)).light, 0.4, accuracy: 0.001, "the light grows with the stars")
        XCTAssertEqual(state(day(6, 13)).current, 1.4, accuracy: 0.001, "the week is the sum of its sections")
    }

    func testFindWithSurplusLight() throws {
        let lernen = routine("Lernen", days: -7...6, done: [-7, -6, 0, 1, 2, 3, 4])
        // Last week 2 of 5 = 0.4, this week 5 of 5 = 1.
        XCTAssertEqual(state(day(4, 13)).light, 1.4, accuracy: 0.001)
        try collect(day(4, 13))
        XCTAssertEqual(state(day(4, 14)).light, 0.4, accuracy: 0.001, "the surplus carries over")
        XCTAssertEqual(stars(day(4, 14)), ["Lernen": 0])
        complete(lernen, 5, at: day(5))
        XCTAssertEqual(state(day(5, 13)).light, 0.6, accuracy: 0.001)
    }

    func testFindFilledPartlyByLastWeek() throws {
        let lernen = routine("Lernen", days: -7...6, done: [-7, -6, -5, 0, 1])
        // Last week 3 of 5 = 0.6, this week 2 of 5 = 0.4.
        try collect(day(1, 13))
        XCTAssertEqual(state(day(1, 14)).light, 0, accuracy: 0.001)
        complete(lernen, 2, at: day(2))
        complete(lernen, 3, at: day(3))
        XCTAssertEqual(stars(day(3, 13)), ["Lernen": 2])
        XCTAssertEqual(state(day(3, 13)).light, 0.4, accuracy: 0.001)
    }

    func testTwoFindsInOneWeek() throws {
        let lernen = routine("Lernen", days: -14...6, done: Array(-14 ... -1) + [0])
        XCTAssertEqual(state(day(0, 13)).light, 2.2, accuracy: 0.001)
        let first = try collect(day(0, 13))
        let second = try collect(day(0, 13).addingTimeInterval(300))
        XCTAssertEqual([first.week, second.week], ["2027-W03", "2027-W03-2"])
        XCTAssertEqual(state(day(0, 14)).light, 0.2, accuracy: 0.001)
        XCTAssertEqual(stars(day(0, 14)), ["Lernen": 0])
        complete(lernen, 1, at: day(1))
        XCTAssertEqual(stars(day(1, 13)), ["Lernen": 1], "counted after the second find")
        XCTAssertEqual(state(day(1, 13)).light, 0.4, accuracy: 0.001)
    }

    func testBeforeAndAfterTheFindOnTheSameDay() throws {
        routine("Vorher", days: -7 ... -1, done: Array(-7 ... -1))
        let lernen = routine("Lernen", days: 0...6, done: [])
        let sport = routine("Sport", days: 0...6, done: [])
        complete(lernen, 4, at: day(4, 10))
        try collect(day(4, 13))
        XCTAssertEqual(stars(day(4, 14)), ["Lernen": 0, "Sport": 0], "10:00 was before the find")
        let before = state(day(4, 14)).light
        complete(sport, 4, at: day(4, 18))
        XCTAssertEqual(stars(day(4, 19)), ["Lernen": 0, "Sport": 1], "18:00 is after it")
        XCTAssertEqual(state(day(4, 19)).light, before + 0.1, accuracy: 0.001)
    }

    func testUndoAndRedoAcrossTheFindGiveNoLightTwice() throws {
        let lernen = routine("Lernen", days: 0...6, done: [0, 1, 2, 3, 4])
        try collect(day(4, 13))
        guard case .success = handler.execute(.reopenOccurrence(id: occurrence(lernen, 0).id)) else { return XCTFail("reopen") }
        XCTAssertEqual(state(day(4, 15)).light, 0, accuracy: 0.001, "light never goes down")
        complete(lernen, 0, at: day(4, 16))
        XCTAssertEqual(state(day(4, 17)).light, 0, accuracy: 0.001, "the same Monday must not count twice")
        complete(lernen, 5, at: day(5))
        XCTAssertEqual(state(day(5, 13)).light, 0.2, accuracy: 0.001, "a real new one still counts")
    }

    func testMondayAfterAFindStartsFresh() throws {
        let lernen = routine("Lernen", days: 0...13, done: [0, 1, 2, 3, 4])
        try collect(day(4, 13))
        complete(lernen, 5, at: day(5))
        XCTAssertEqual(stars(day(7, 9)), ["Lernen": 0])
        complete(lernen, 7, at: day(7))
        XCTAssertEqual(stars(day(7, 13)), ["Lernen": 1])
        XCTAssertEqual(state(day(7, 13)).light, 0.4, accuracy: 0.001, "Saturday's star and Monday's")
    }

    func testDeletedRoutineAfterAFind() throws {
        let lernen = routine("Lernen", days: 0...6, done: [0, 1, 2, 3, 4])
        let sport = routine("Sport", days: 0...6, done: [0, 1, 2, 3, 4])
        try collect(day(4, 13))
        complete(sport, 5, at: day(5))
        XCTAssertEqual(state(day(5, 13)).light, 0.1, accuracy: 0.001)
        guard case .success = handler.execute(.deleteRoutine(id: lernen.id)) else { return XCTFail("delete") }
        XCTAssertEqual(stars(day(5, 14)), ["Sport": 1])
        XCTAssertGreaterThanOrEqual(state(day(5, 14)).light, 0.1 - 0.001, "deleting takes nothing away")
    }

    func testRecoveryDayAfterAFind() throws {
        let lernen = routine("Lernen", days: 0...6, done: [0, 1, 2, 3, 4])
        try collect(day(4, 13))
        _ = handler.execute(.setExplicitPreference(key: CommandHandler.recoveryKeyPrefix + DateFormatter.isoDate.string(from: day(6)), value: "ja"))
        complete(lernen, 5, at: day(5))
        // Sunday asks for nothing: 6 planned, target 4.
        XCTAssertEqual(stars(day(5, 13)), ["Lernen": 1])
        XCTAssertEqual(state(day(5, 13)).light, 0.25, accuracy: 0.001)
    }

    func testWhatMustBeFollowsTheSameRule() throws {
        routine("Vorher", days: -7 ... -1, done: Array(-7 ... -1))
        let pills = routine("Tabletten", days: 0...6, done: [0, 1, 2, 3], kind: .must)
        try collect(day(3, 13))
        XCTAssertEqual(stars(day(3, 14)), ["Was sein muss": 0])
        let before = state(day(3, 14)).light
        complete(pills, 4, at: day(4))
        XCTAssertEqual(stars(day(4, 13)), ["Was sein muss": 1])
        XCTAssertEqual(state(day(4, 13)).light, before + 1.0 / 7, accuracy: 0.001)
    }

    // MARK: As before

    func testWeekWithoutAFindCountsAsBefore() {
        routine("Lernen", days: 0...6, done: [0, 1, 2])
        XCTAssertEqual(stars(day(4, 13)), ["Lernen": 3])
        XCTAssertEqual(state(day(4, 13)).light, 0.6, accuracy: 0.001)
    }

    func testOldFindsWithoutDateCountTheWholeWeek() {
        routine("Lernen", days: -7...6, done: [-7, -6, -5, -4, -3, 0, 1, 2])
        for json in [#"{"week":"2027-W03","kind":"comet","seed":4,"cost":1}"#, #"{"week":"2027-W02","kind":"moon","seed":2}"#] {
            let week = json.contains("W03") ? "2027-W03" : "2027-W02"
            _ = handler.execute(.keepSkyFind(key: SkyReward.keyPrefix + week, value: json))
        }
        XCTAssertEqual(stars(day(4, 13)), ["Lernen": 3], "no date: the whole week, as before")
        // W02 is used up by its old find, W03 gives 0.6, the find with cost 1 takes it: nothing negative.
        XCTAssertEqual(state(day(4, 13)).light, 0, accuracy: 0.001)
    }

    func testStoredWeeksStayValid() {
        routine("Lernen", days: 0...6, done: [0])
        _ = handler.execute(.keepSkyFind(key: SkyReward.lightPrefix + "2027-W01", value: "0.6000"))
        XCTAssertEqual(state(day(4, 13)).light, 0.8, accuracy: 0.001)
    }

    func testPlanFitStillCountsTheWholeWeek() throws {
        let lernen = routine("Lernen", days: 0...6, done: [0, 1, 2, 3, 4])
        try collect(day(4, 13))
        complete(lernen, 5, at: day(5))
        let span = SkyReward.iso.dateInterval(of: .weekOfYear, for: day(0))!
        XCTAssertEqual(WeekGoal.goals(in: lernen.occurrences, week: span).first?.done, 6)
    }
}
