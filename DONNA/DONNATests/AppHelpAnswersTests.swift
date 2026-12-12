import XCTest
@testable import DONNA

/// B7: questions about DONNA itself are answered from fixed text, everything else
/// still goes to Gemini.
final class AppHelpAnswersTests: XCTestCase {

    func testDetectsAppQuestions() {
        XCTAssertEqual(AppHelpAnswers.detect("Was kannst du eigentlich?"), .capabilities)
        XCTAssertEqual(AppHelpAnswers.detect("Wie mache ich das rückgängig?"), .undo)
        XCTAssertEqual(AppHelpAnswers.detect("Was sieht Google von meinen Daten?"), .privacy)
        XCTAssertEqual(AppHelpAnswers.detect("Die Wochenansicht lädt nicht"), .appProblem)
        XCTAssertEqual(AppHelpAnswers.detect("DONNA stürzt ab"), .appProblem)
    }

    func testLeavesRequestsToGemini() {
        for text in ["Friseur morgen 15:30", "Sport geht heute nicht", "Ich schaffe das heute nicht",
                     "Verschiebe Lernen auf 20 Uhr", "Ich habe aus Versehen den Termin gelöscht",
                     "Erinnere mich an Hausaufgaben bis Freitag", "Termin morgen 18 Uhr"] {
            XCTAssertNil(AppHelpAnswers.detect(text), text)
        }
    }

    func testEveryTopicHasAnAnswer() {
        for topic in AppHelpAnswers.Topic.allCases {
            XCTAssertFalse(AppHelpAnswers.answer(topic).isEmpty)
            XCTAssertFalse(AppHelpAnswers.answer(topic).contains("!"), "Ton: keine Ausrufezeichen")
        }
    }
}
