import XCTest
@testable import DONNA

/// Structured output (B1): Gemini answers as JSON, InternalAssistantClient maps it
/// back to the tagged text format, ResponseParser reads it as before.
final class StructuredOutputTests: XCTestCase {

    private func parse(_ json: String) throws -> ParsedAIResponse {
        let tagged = try XCTUnwrap(InternalAssistantClient.taggedText(fromStructuredJSON: json))
        return try ResponseParser().parse(tagged)
    }

    func testClarificationMapsToTag() throws {
        let p = try parse(#"{"type":"clarification","text":"Wie soll der Termin heißen?","proposal":null}"#)
        XCTAssertEqual(p.outputType, .clarification)
        XCTAssertEqual(p.content, "Wie soll der Termin heißen?")
        XCTAssertNil(p.proposalJSON)
    }

    func testProposalKeepsDataAndDropsNulls() throws {
        let json = #"{"type":"proposal","text":"Termin \"Friseur\" morgen um 15:30 Uhr.","proposal":{"type":"createEvent","title":"Friseur","date":"2026-12-13","startHour":15,"startMinute":30,"endHour":16,"endMinute":30,"isAllDay":false,"notes":null,"prepMinutes":null}}"#
        let p = try parse(json)
        XCTAssertEqual(p.outputType, .proposal)
        XCTAssertEqual(p.content, "Termin \"Friseur\" morgen um 15:30 Uhr.")
        let data = try XCTUnwrap(p.proposalJSON?.data(using: .utf8))
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["type"] as? String, "createEvent")
        XCTAssertEqual(obj["title"] as? String, "Friseur")
        XCTAssertEqual(obj["startHour"] as? Int, 15)
        XCTAssertNil(obj["notes"], "null fields are dropped")
        XCTAssertNil(obj["prepMinutes"], "null fields are dropped")
    }

    func testProposalWithoutDataFallsBackToInterpretationPath() throws {
        let p = try parse(#"{"type":"proposal","text":"Soll ich das eintragen?","proposal":null}"#)
        XCTAssertEqual(p.outputType, .proposal)
        XCTAssertNil(p.proposalJSON, "orchestrator then treats it as interpretation")
    }

    func testRecoveryDayProposal() throws {
        let p = try parse(#"{"type":"proposal","text":"Okay, ich reduziere heute.","proposal":{"type":"startRecoveryDay","reason":null}}"#)
        XCTAssertEqual(p.proposalJSON, #"{"type":"startRecoveryDay"}"#)
    }

    func testNonJSONTextIsNotMapped() {
        XCTAssertNil(InternalAssistantClient.taggedText(fromStructuredJSON: "[INTERPRETATION] Hallo"))
        XCTAssertNil(InternalAssistantClient.taggedText(fromStructuredJSON: #"{"type":"unknown","text":"x"}"#))
    }

    func testSchemaIsSerializable() throws {
        XCTAssertTrue(JSONSerialization.isValidJSONObject(InternalAssistantClient.responseSchema))
    }

    func testProposalFieldsAreRequiredSoRecurrenceIsNotDropped() throws {
        let props = try XCTUnwrap(InternalAssistantClient.responseSchema["properties"] as? [String: Any])
        let proposal = try XCTUnwrap(props["proposal"] as? [String: Any])
        let required = try XCTUnwrap(proposal["required"] as? [String])
        XCTAssertTrue(required.contains("recurrence"))
        XCTAssertTrue(required.contains("isAllDay"))
    }

    func testOnlyOverloadAndNetworkErrorsFallBack() {
        XCTAssertTrue(InternalAssistantClient.isRetryable(.apiError(503, "")))
        XCTAssertTrue(InternalAssistantClient.isRetryable(.apiError(429, "")))
        XCTAssertTrue(InternalAssistantClient.isRetryable(.networkError("Zeitüberschreitung")))
        XCTAssertFalse(InternalAssistantClient.isRetryable(.apiError(400, "")))
        XCTAssertFalse(InternalAssistantClient.isRetryable(.missingAPIKey))
    }
}
