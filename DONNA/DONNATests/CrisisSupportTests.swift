import XCTest
@testable import DONNA

final class CrisisSupportTests: XCTestCase {

    func testDetectsClearStatements() {
        for text in ["Ich will nicht mehr leben", "manchmal denke ich an Suizid", "Ich möchte sterben",
                     "Ich will mir etwas antun"] {
            XCTAssertTrue(CrisisSupport.detect(text), text)
        }
    }

    func testExhaustionStillGoesToRecoveryDay() {
        for text in ["Ich schaffe das heute nicht", "Ich bin erschöpft", "Zu viel gerade",
                     "Ich bin krank", "Termin morgen 18 Uhr", "Das Projekt bringt mich um den Schlaf"] {
            XCTAssertFalse(CrisisSupport.detect(text), text)
        }
    }

    func testAnswerNamesHelpAndEmergencyNumber() {
        XCTAssertTrue(CrisisSupport.answer.contains("0800 111 0 111"))
        XCTAssertTrue(CrisisSupport.answer.contains("116 123"))
        XCTAssertTrue(CrisisSupport.answer.contains("112"))
        XCTAssertFalse(CrisisSupport.answer.contains("!"))
    }
}
