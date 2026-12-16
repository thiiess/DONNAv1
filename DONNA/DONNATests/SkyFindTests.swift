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
    private func ago(_ days: Double) -> Date { sunday.addingTimeInterval(-days * 86_400) }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        defaults.removePersistentDomain(forName: "SkyFindTests")
    }

    private func done(_ days: [Double]) -> [RoutineOccurrence] {
        let routine = Routine(title: "Sport", frequency: .daily, durationMinutes: 30)
        context.insert(routine)
        return days.map { let o = RoutineOccurrence(routine: routine, scheduledDate: ago($0), status: .completed, completedAt: ago($0)); context.insert(o); return o }
    }
    private func waiting(_ o: [RoutineOccurrence], _ finds: [SkyFind] = [], at now: Date? = nil) -> SkyReward.Waiting? {
        SkyReward.waiting(occurrences: o, finds: finds, now: now ?? sunday, defaults: defaults)
    }

    func testOpensAtTheLookBackAndDoesNotExpire() {
        let o = done([1, 2, 3])
        XCTAssertEqual(waiting(o)?.week, "2027-W03")
        XCTAssertEqual(waiting(o)?.stars.count, 3)
        XCTAssertNil(waiting(o, at: ago(0.2)), "Sunday afternoon is too early")
        XCTAssertEqual(waiting(o, at: sunday.addingTimeInterval(10 * 86_400))?.week, "2027-W03", "still there a week later")
        XCTAssertNil(waiting(done([1]).suffix(1)), "too few stars are not mentioned")
    }

    func testOpenedOnceAndKept() {
        let w = waiting(done([1, 2, 3, 4]))!
        let first = SkyReward.open(w, modelContext: context, roll: 0.999, pick: 0)
        XCTAssertEqual(first?.kind.rarity, .legendary)
        XCTAssertEqual(SkyReward.open(w, modelContext: context, roll: 0, pick: 0), first, "opening again does not draw again")
        XCTAssertEqual(SkyReward.finds(modelContext: context).count, 1)
        XCTAssertNil(waiting(done([1, 2, 3, 4]), SkyReward.finds(modelContext: context)))
        XCTAssertEqual(WidgetBridge.makeSnapshot(modelContext: context, previous: nil, now: sunday).finds, [first!])
    }

    func testChancesAndPromises() {
        for stars in [3, 7, 14, 50] { XCTAssertEqual(SkyFind.chances(stars: stars).reduce(0, +), 100) }
        XCTAssertGreaterThan(SkyFind.chances(stars: 14)[3], SkyFind.chances(stars: 3)[3])
        var owned: [SkyFind] = []
        for n in 1...15 { owned.append(.draw(week: "w\(n)", stars: 3, owned: owned, roll: 0, pick: 0.5, seed: n)) }
        XCTAssertEqual(owned[3].kind.rarity, .rare)
        XCTAssertEqual(owned[11].kind.rarity, .epic)
        XCTAssertEqual(Set(owned.prefix(6).map(\.kind)).count, 6, "new ones first")
    }

    func testFindsKeepTheirPlaceAndRareOnesStayVisible() {
        let kinds: [SkyFind.Kind] = [.blackHole, .moon, .comet, .moon, .moon, .moon, .moon, .moon, .galaxy]
        let finds = kinds.enumerated().map { SkyFind(week: "w\($0.offset)", kind: $0.element, seed: 1) }
        let before = SkyFind.placed(Array(finds.prefix(3))), after = SkyFind.placed(finds)
        XCTAssertEqual(before[0].x, after[0].x)
        XCTAssertEqual(after[0].find.kind, .blackHole, "not covered by a later moon")
        XCTAssertEqual(after[1].find.kind, .galaxy)
        XCTAssertEqual(after.count, 7)
    }

    func testFilesFromBeforeStillOpen() throws {
        let old = ##"{"recent":[],"older":4,"accentHex":"#E8A06A","backgroundHex":"#16120F"}"##
        XCTAssertNil(try JSONDecoder().decode(SkySnapshot.self, from: Data(old.utf8)).finds)
    }
}
