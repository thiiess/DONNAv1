import SwiftData
import XCTest
@testable import DONNA

@MainActor
final class SkyTests: XCTestCase {

    private let now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 20, hour: 18))!
    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
    private func snapshot(_ dates: [Date], previous: SkySnapshot? = nil, at date: Date? = nil) -> SkySnapshot {
        .merged(completions: dates, previous: previous, now: date ?? now, accentHex: "#74B6D6", backgroundHex: "#101419")
    }

    func testOneStarPerCompletionOfTheLastSevenDays() {
        let sky = Sky(snapshot: snapshot([ago(0.1), ago(0.2), ago(3), ago(6), ago(9), ago(30)]), at: now)
        XCTAssertEqual(sky.week.count, 4)
        XCTAssertEqual(sky.distant.count, 2)
        XCTAssertEqual(sky.week.filter(\.isAnchor).count, 3, "one anchor per day")
    }

    func testAWeekWithoutRoutinesLosesNoStars() {
        let before = snapshot([ago(1), ago(2), ago(20)])
        let later = now.addingTimeInterval(10 * 86_400)
        let sky = Sky(snapshot: before, at: later)
        XCTAssertEqual(sky.week.count + sky.distant.count, 3)
        let muchLater = now.addingTimeInterval(40 * 86_400)
        // Routine deleted in the meantime: no completions left in the database.
        let after = snapshot([], previous: before, at: muchLater)
        XCTAssertEqual(Sky(snapshot: after, at: muchLater).distant.count, 3)
        XCTAssertEqual(snapshot([], previous: after, at: muchLater), after, "counting again must not add stars")
    }

    func testUndoTakesTheStarBack() {
        let done = snapshot([ago(0.1)])
        XCTAssertTrue(Sky(snapshot: snapshot([], previous: done), at: now).week.isEmpty)
    }

    func testStarsStayInPlaceAndInsideTheSky() {
        let s = snapshot((0..<60).map { ago(Double($0) * 0.3) })
        XCTAssertEqual(Sky(snapshot: s, at: now), Sky(snapshot: s, at: now))
        for star in Sky(snapshot: s, at: now).week {
            XCTAssertTrue((0.05...0.95).contains(star.x) && (0.1...0.7).contains(star.y))
        }
    }

    func testFileContainsNoTitles() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "sky-test-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let s = snapshot([ago(1)])
        try s.save(to: url)
        XCTAssertEqual(SkySnapshot.load(from: url), s)
        let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]).keys
        XCTAssertEqual(Set(keys), ["recent", "older", "accentHex", "backgroundHex"])
    }
}
