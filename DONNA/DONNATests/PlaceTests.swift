import XCTest
import SwiftData
@testable import DONNA

/// Addresses on appointments, and settling a routine that was something else for a day.
@MainActor
final class PlaceTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private var handler: CommandHandler { CommandHandler(modelContext: context) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func day(_ n: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: n, to: Date())!)!
    }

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
    private func chat() -> InteractionOrchestrator { InteractionOrchestrator(modelContext: context, persistsCheckIn: false) }
    @discardableResult
    private func event(_ title: String = "Studie", place: String? = nil, on n: Int = 2) -> CalendarEvent {
        _ = handler.execute(.createEvent(title: title, start: day(n, 10), end: day(n, 11), locked: false, notes: nil, location: place))
        return all(CalendarEvent.self).first { $0.title == title }!
    }

    func testLinks() {
        XCTAssertEqual(MapLink.google("Bahnhofstraße 3, 20095 Hamburg")?.absoluteString, "https://www.google.com/maps/search/?api=1&query=Bahnhofstra%C3%9Fe%203,%2020095%20Hamburg")
        XCTAssertEqual(MapLink.apple("Café A+B & C")?.absoluteString, "https://maps.apple.com/?q=Caf%C3%A9%20A%2BB%20%26%20C")
        XCTAssertNil(MapLink.google("  "))
        XCTAssertNotNil(MapLink.web("https://uni-hamburg.zoom.us/j/123"))
        XCTAssertNil(MapLink.web("Bahnhofstraße 3"))
    }

    func testPlaceIsKeptChangedAndUndone() {
        let event = event(place: "Bahnhofstr. 3")
        XCTAssertEqual(event.location, "Bahnhofstr. 3")
        var changes = EventChanges()
        changes.title = .set("Nutzerstudie")
        _ = handler.execute(.updateEvent(id: event.id, changes: changes))
        XCTAssertEqual(event.location, "Bahnhofstr. 3", "other changes leave it alone")
        changes.location = .clear
        _ = handler.execute(.updateEvent(id: event.id, changes: changes))
        XCTAssertNil(event.location)
        _ = handler.execute(.undo)
        XCTAssertEqual(all(CalendarEvent.self)[0].location, "Bahnhofstr. 3")
        _ = handler.execute(.deleteEvent(id: event.id))
        _ = handler.execute(.undo)
        XCTAssertEqual(all(CalendarEvent.self)[0].location, "Bahnhofstr. 3")
    }

    func testSeriesHasItEverywhere() {
        _ = handler.execute(.createEventSeries(title: "Kurs", start: day(1, 10), end: day(1, 11), locked: false, notes: nil, recurrence: .weekly, location: "Raum 5"))
        let series = all(CalendarEvent.self)
        XCTAssertGreaterThan(series.count, 1)
        XCTAssertTrue(series.allSatisfy { $0.location == "Raum 5" })
    }

    func testCardCarriesThePlace() {
        var draft = ProposalDraft(json: #"{"type":"createEvent","title":"Arzt","date":"2026-12-18","startHour":16,"endHour":17,"location":"Bahnhofstr. 3"}"#)!
        XCTAssertEqual(draft.summary, "Termin „Arzt“ am Freitag, 18. Dezember von 16:00 bis 17:00 Uhr. Ort: Bahnhofstr. 3.")
        draft.place = ""
        XCTAssertTrue(draft.json()!.contains(#""location":"""#))
        let none = ProposalDraft(json: #"{"type":"updateEvent","title":"Arzt","date":"2026-12-18","startHour":16,"endHour":17}"#)!
        XCTAssertFalse(none.json()!.contains("location"), "nothing said, nothing changed")
    }

    func testAddressByChatStaysOnTheDevice() async {
        event("Zahnarzt")
        let chat = chat()
        for text in ["Die Adresse vom Zahnarzt ist Bahnhofstr. 3, 20095 Hamburg", "Adresse Zahnarzt: Bahnhofstr. 3, 20095 Hamburg"] {
            XCTAssertTrue(chat.staysLocal(text), text)
            await chat.process(userInput: text)
            XCTAssertEqual(chat.phase, .awaitingConsent, text)
            XCTAssertNil(all(CalendarEvent.self)[0].location, "asked first")
            chat.confirm()
            XCTAssertEqual(all(CalendarEvent.self)[0].location, "Bahnhofstr. 3, 20095 Hamburg")
            _ = handler.execute(.undo)
        }
        XCTAssertEqual(all(CalendarEvent.self)[0].startTime, day(2, 10))
        for text in ["Wie ist die Adresse vom Zahnarzt?", "Vor Ort ist es schön", "Die Adresse vom Friseur ist Weg 1"] {
            XCTAssertNil(PlaceTalk.proposal(in: text, subject: nil, last: nil, modelContext: context), text)
        }
    }

    // MARK: Fußball instead of sport

    private func football(on n: Int, hour: Int) -> RoutineOccurrence {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Sport", frequency: .daily, preferredTimeOfDay: nil, durationMinutes: 60, category: .sport, isFlexible: true)))
        let routine = all(Routine.self)[0]
        _ = handler.execute(.planRoutineOnce(routineID: routine.id, title: "Fußball", start: day(n, hour), minutes: 120))
        return all(RoutineOccurrence.self).first { $0.titleOverride == "Fußball" }!
    }

    func testFootballIsAskedAboutAndCountsAsSport() {
        let occ = football(on: 1, hour: 17)
        // Without the other days, which still need a time.
        XCTAssertNil(OpenQuestion.next(in: [occ], focus: nil, now: day(1, 18)), "still playing")
        XCTAssertEqual(OpenQuestion.next(in: [occ], focus: nil, now: day(1, 19, 5))?.kind, .review)
        XCTAssertEqual(OpenQuestion.next(in: [occ], focus: nil, now: day(2, 9))?.kind, .review, "also the morning after")
        XCTAssertNil(OpenQuestion.next(in: [occ], focus: nil, now: day(3, 9)))
        _ = handler.execute(.completeOccurrence(id: occ.id))
        XCTAssertEqual(occ.status, .completed)
        XCTAssertEqual(occ.routine?.title, "Sport")
        XCTAssertNil(OpenQuestion.next(in: [occ], focus: nil, now: day(1, 20)))
    }

    func testFollowUpComesAfterTheRealLength() {
        let occ = football(on: 1, hour: 17)
        let plan = NotificationPlanner.plan(modelContext: context, settings: NotificationSettings(followUps: true), now: day(0, 12))
        let ask = plan.first { $0.id == NotificationPlanner.followUpID(occ.id) }
        XCTAssertEqual(ask?.date, day(1, 19, 10))
        XCTAssertEqual(ask?.title, "Fußball")
    }

    func testAskingIsOnUntilSwitchedOff() {
        let defaults = UserDefaults(suiteName: "PlaceTests")!
        defaults.removePersistentDomain(forName: "PlaceTests")
        XCTAssertTrue(NotificationSettings(defaults: defaults).followUps)
        defaults.set(false, forKey: NotificationSettings.followUpEnabledKey)
        XCTAssertFalse(NotificationSettings(defaults: defaults).followUps)
    }

    func testThePlaceMovesAlongWhenAnAppointmentCountsAsRoutine() {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Sport", frequency: .daily, preferredTimeOfDay: day(0, 7), durationMinutes: 60, category: .sport)))
        let event = event("Gym", place: "Osterstr. 1", on: 1)
        let occ = all(RoutineOccurrence.self).first { cal.isDate($0.scheduledDate, inSameDayAs: day(1)) }!
        _ = handler.execute(.countAsRoutine(occurrenceID: occ.id, eventID: event.id, title: "Gym", start: day(1, 10), minutes: 60))
        XCTAssertEqual(occ.place, "Osterstr. 1")
        _ = handler.execute(.rescheduleOccurrence(id: occ.id, newDate: day(1, 11)))
        XCTAssertEqual(occ.place, "Osterstr. 1")
        _ = handler.execute(.rescheduleOccurrence(id: occ.id, newDate: day(1, 11), place: .set("Weg 2")))
        _ = handler.execute(.undo)
        XCTAssertEqual(all(RoutineOccurrence.self).first { $0.id == occ.id }?.place, "Osterstr. 1")
    }
}
