import XCTest
import SwiftData
@testable import DONNA

// Step 7 after run 3: small ones (R3-19 to R3-22) and the retry after a timeout.
@MainActor
final class Run3SmallTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 12))!

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        try XCTSkipIf(ModelNetworkGate.isOpen, "eval run: these tests must never reach Gemini")
    }

    private func chat() -> InteractionOrchestrator {
        InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { [now] in now })
    }

    // MARK: R3-22 contrast

    private static func luminance(_ hex: String) -> Double {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = Int(h, radix: 16) ?? 0
        let bytes: [Int] = [(v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]
        let c: [Double] = bytes.map { (byte: Int) -> Double in
            let x = Double(byte) / 255
            return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        let r: Double = 0.2126 * c[0]
        let g: Double = 0.7152 * c[1]
        let b: Double = 0.0722 * c[2]
        return r + g + b
    }
    private static func contrast(_ a: String, _ b: String) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    func testGreyThreeReadsOnEveryCardOfEveryTheme() {
        for theme in DONNATheme.allCases {
            for surface in [theme.surfaceHex, theme.elevatedHex, theme.bubbleHex, theme.backgroundHex] {
                let ratio = Self.contrast(DS.Colors.textTertiaryHex, surface)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(theme.name) \(surface): \(ratio)")
            }
        }
        XCTAssertGreaterThanOrEqual(Self.contrast(DS.Colors.textTertiaryHex, DONNATheme.ozean.elevatedHex), 4.8, "Ozean's proposal card was 4.4")
    }

    // MARK: Retry after a timeout

    func testPassingFailuresOfferRetry() {
        XCTAssertTrue(InteractionOrchestrator.isPassing(URLError(.timedOut)))
        XCTAssertTrue(InteractionOrchestrator.isPassing(AssistantError.networkError("timeout")))
        XCTAssertTrue(InteractionOrchestrator.isPassing(AssistantError.offline))
        XCTAssertTrue(InteractionOrchestrator.isPassing(AssistantError.apiError(503, "")))
        XCTAssertTrue(InteractionOrchestrator.isPassing(AssistantError.apiError(500, "")))
    }

    func testLastingFailuresOfferNoRetry() {
        XCTAssertFalse(InteractionOrchestrator.isPassing(AssistantError.missingAPIKey))
        XCTAssertFalse(InteractionOrchestrator.isPassing(AssistantError.apiError(401, "")))
        XCTAssertFalse(InteractionOrchestrator.isPassing(AssistantError.apiError(400, "")))
        XCTAssertFalse(InteractionOrchestrator.isPassing(URLError(.cancelled)))
    }

    func testRetrySendsTheSameSentence() {
        let c = chat()
        XCTAssertNil(c.retry(for: InteractionOrchestrator.retryLabel), "nothing failed yet")
        c.offerRetry(after: URLError(.timedOut), for: "Am Donnerstag nach der Uni Wäsche waschen")
        XCTAssertEqual(c.quickReplies, [InteractionOrchestrator.retryLabel])
        XCTAssertEqual(c.retry(for: InteractionOrchestrator.retryLabel), "Am Donnerstag nach der Uni Wäsche waschen")
        XCTAssertNil(c.retry(for: "nochmal"), "only the button, not any word")
    }

    func testNewSentenceClearsRetry() async {
        let c = chat()
        c.offerRetry(after: URLError(.timedOut), for: "Zahnarzt Freitag 10 Uhr irgendwas")
        await c.process(userInput: "Was steht heute an?")
        XCTAssertNil(c.retry(for: InteractionOrchestrator.retryLabel))
        XCTAssertFalse(c.quickReplies.contains(InteractionOrchestrator.retryLabel))
    }

    func testBlockedRequestOffersNoRetry() async {
        // In tests the network door answers 400: not a passing failure, so no button.
        let c = chat()
        await c.process(userInput: "Kannst du mir einen Plan für meine Bachelorarbeit machen, grob?")
        XCTAssertFalse(c.quickReplies.contains(InteractionOrchestrator.retryLabel))
    }

    // Check before the alpha: Ben's second and third sentence repeated the whole question.
    func testWarmAnswerDoesNotRepeatTheQuestion() async {
        context.insert(Routine(title: "Gym", frequency: .daily, durationMinutes: 60))
        context.insert(Routine(title: "Lesen", frequency: .daily, durationMinutes: 20))
        try? context.save()
        let c = chat()
        await c.process(userInput: "sorry ich war total weg")
        XCTAssertTrue(c.lastAssistantMessage?.contains(ReturnFlow.question) == true, c.lastAssistantMessage ?? "")
        await c.process(userInput: "ich weiß nicht wo ich anfangen soll")
        let second = c.lastAssistantMessage ?? ""
        XCTAssertFalse(second.contains(ReturnFlow.question), second)
        XCTAssertTrue(second.hasPrefix("Das ist völlig in Ordnung.") && second.contains("Tipp an"), second)
        XCTAssertTrue(c.quickReplies.contains("Gym") && c.quickReplies.contains(ReturnFlow.finishLabel))
        await c.process(userInput: "Gym")
        await c.process(userInput: "können wir das kleiner machen?")
        XCTAssertFalse(c.quickReplies.contains("Gym"), "what was ticked stays ticked")
        XCTAssertTrue(c.quickReplies.contains("Lesen"))
    }
}
