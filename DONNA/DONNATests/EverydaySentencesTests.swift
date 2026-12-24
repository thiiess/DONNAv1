import XCTest
import SwiftData
@testable import DONNA

// 30 everyday sentences, written on 24.12.2026 BEFORE looking at the parsing code, and not changed
// afterwards (last fixes before run 2, docs/usertests/before-run-2.md). 15 must become cards on the
// device, 15 must NOT be caught by the reader of simple entries (they go their existing way).

@MainActor
final class EverydaySentencesTests: XCTestCase {
    private let cal = Calendar.current

    private func day(_ offset: Int, _ hour: Int = 0, _ minute: Int = 0, from base: Date) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: base)!)!
    }
    /// The next given weekday (1 = Sunday) strictly after `base`, as DayWords counts it.
    private func next(_ weekday: Int, after base: Date, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        let d = (1...7).map { day($0, from: base) }.first { cal.component(.weekday, from: $0) == weekday }!
        return day(0, hour, minute, from: d)
    }
    /// A fixed Thursday, 9:00, at least a week ahead.
    private var now: Date {
        let base = day(7, from: Date())
        return day(0, 9, from: next(5, after: base))
    }

    enum Want {
        case event(String, Date, Date)
        case task(String, Date)
    }

    private func positives() -> [(String, [Want])] {
        let n = now
        let h = { (d: Date, m: Int) in d.addingTimeInterval(TimeInterval(m * 60)) }
        return [
            ("zahnarzt mi 8:30", [.event("zahnarzt", next(4, after: n, 8, 30), h(next(4, after: n, 8, 30), 60))]),
            ("elternabend donnerstag 19 uhr", [.event("elternabend", next(5, after: n, 19), next(5, after: n, 20))]),
            ("schicht fr 15-20", [.event("schicht", next(6, after: n, 15), next(6, after: n, 20))]),
            ("Zahnarzt morgen um 10", [.event("zahnarzt", day(1, 10, from: n), day(1, 11, from: n))]),
            ("geschenk für lea bis samstag", [.task("geschenk für lea", next(7, after: n))]),
            ("friseur di 9 uhr", [.event("friseur", next(3, after: n, 9), next(3, after: n, 10))]),
            ("physio freitag 10:30", [.event("physio", next(6, after: n, 10, 30), next(6, after: n, 11, 30))]),
            ("kaffee mit tom morgen 16 uhr", [.event("kaffee mit tom", day(1, 16, from: n), day(1, 17, from: n))]),
            ("arzttermin am montag um 8.30", [.event("arzttermin", next(2, after: n, 8, 30), next(2, after: n, 9, 30))]),
            ("steuererklärung bis freitag", [.task("steuererklärung", next(6, after: n))]),
            ("geburtstagskarte für mama bis morgen", [.task("geburtstagskarte für mama", day(1, from: n))]),
            ("training mo 18-19:30", [.event("training", next(2, after: n, 18), next(2, after: n, 19, 30))]),
            ("zahnarzt mi 8.30 elternabend do 19uhr", [
                .event("zahnarzt", next(4, after: n, 8, 30), next(4, after: n, 9, 30)),
                .event("elternabend", next(5, after: n, 19), next(5, after: n, 20)),
            ]),
            ("übermorgen 14 uhr bewerbungsgespräch", [.event("bewerbungsgespräch", day(2, 14, from: n), day(2, 15, from: n))]),
            ("meeting heute 15:30", [.event("meeting", day(0, 15, 30, from: n), day(0, 16, 30, from: n))]),
        ]
    }

    private let negatives = [
        "verschieb den zahnarzt auf freitag",
        "was hab ich morgen um 10",
        "jeden montag 18 uhr training",
        "ich will jeden tag um 7 lesen",
        "morgen uni",
        "zahnarzt morgen",
        "lösch den termin am freitag",
        "hab do keine schicht, dafür fr 15-20",
        "mach das so um 15 uhr",
        "kannst du mir morgen um 10 helfen",
        "wie spät ist es",
        "nicht am freitag um 10",
        "zahnarzt morgen um 10 oder 11",
        "ich bin morgen um 10 beim zahnarzt glaube ich",
        "alle zwei wochen dienstag 19 uhr chor",
    ]

    func testFifteenSentencesBecomeCardsOnTheDevice() {
        var failed: [String] = []
        for (text, wants) in positives() {
            guard let reading = SimpleEntry.read(text, now: now), reading.unread.isEmpty, reading.items.count == wants.count else {
                failed.append(text); continue
            }
            for (item, want) in zip(reading.items, wants) {
                switch (item, want) {
                case let (.event(title, start, end), .event(wt, ws, we)):
                    if title.lowercased() != wt || start != ws || end != we { failed.append("\(text) → \(title) \(start)–\(end)") }
                case let (.task(title, due), .task(wt, wd)):
                    if title.lowercased() != wt || !cal.isDate(due, inSameDayAs: wd) { failed.append("\(text) → \(title) \(due)") }
                default:
                    failed.append("\(text) → wrong kind")
                }
            }
        }
        XCTAssertEqual(failed, [], "not read as wanted")
    }

    func testFifteenSentencesAreNotCaught() {
        let caught = negatives.filter { SimpleEntry.read($0, now: now) != nil }
        XCTAssertEqual(caught, [], "caught although they must go their existing way")
    }
}
