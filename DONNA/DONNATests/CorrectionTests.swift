import XCTest
import SwiftData
@testable import DONNA

/// Third round of alpha feedback (screenshots of 16.12.2026).
@MainActor
final class CorrectionTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private var handler: CommandHandler { CommandHandler(modelContext: context) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func day(_ n: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: n, to: Date())!)!
    }
    /// Wednesday, 16 December 2026, 12:25 — when it happened.
    private let then = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12, minute: 25))!
    private func december(_ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d))! }
    private func weekday(_ n: Int) -> String {
        day(n).formatted(Date.FormatStyle(locale: Locale(identifier: "de_DE")).weekday(.wide))
    }
    private func numeric(_ n: Int) -> String { let c = cal.dateComponents([.day, .month], from: day(n)); return "\(c.day!).\(c.month!)." }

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
    private func flexibleSport(interval: Int = 2) -> Routine {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(title: "Sport", frequency: .custom, preferredTimeOfDay: nil, durationMinutes: 60, category: .sport,
                                                                         isFlexible: true, intervalDays: interval, startDate: day(0))))
        return all(Routine.self)[0]
    }
    private func offsets(_ routine: Routine) -> [Int] {
        routine.occurrences.map { cal.dateComponents([.day], from: day(0), to: cal.startOfDay(for: $0.scheduledDate)).day! }.sorted()
    }

    // MARK: Days

    func testDaysAreWorkedOutOnTheDevice() {
        XCTAssertEqual(DayWords.single(in: "Freitag 10:50-11:20 Studie", now: then), december(18))
        XCTAssertEqual(DayWords.corrected(december(19), for: "Freitag 10:50-11:20 Studie", now: then), december(18))
        XCTAssertNil(DayWords.corrected(december(18), for: "Freitag 10:50-11:20 Studie", now: then))
        XCTAssertEqual(DayWords.corrected(december(18), for: "morgen um 9 Zahnarzt", now: then), december(17))
        XCTAssertEqual(DayWords.corrected(december(20), for: "Guten Morgen, Freitag Kino um 20 Uhr", now: then), december(18))
        XCTAssertNil(DayWords.corrected(december(25), for: "Nächsten Freitag Kino", now: then), "could mean the week after")
        XCTAssertNil(DayWords.corrected(december(23), for: "Mittwoch in einer Woche Kino", now: then))
        XCTAssertNil(DayWords.single(in: "Freitag oder Samstag Kino", now: then))
        XCTAssertNil(DayWords.single(in: "Jeden Freitag Kino", now: then))
        XCTAssertNil(DayWords.single(in: "freitags Kino", now: then))
        XCTAssertNil(DayWords.single(in: "Kino um 20 Uhr", now: then))
        XCTAssertEqual(DayWords.single(in: "Kino am 3. Januar", now: then), cal.date(from: DateComponents(year: 2027, month: 1, day: 3)))
        XCTAssertTrue(DayWords.table(now: then).contains("Freitag = 2026-12-18"))
    }

    func testTheCardSaysWhatIsEntered() {
        let draft = ProposalDraft(json: #"{"type":"createEvent","title":"Studie","date":"2026-12-18","startHour":10,"startMinute":50,"endHour":11,"endMinute":20}"#)!
        XCTAssertEqual(draft.summary, "Termin „Studie“ am Freitag, 18. Dezember von 10:50 bis 11:20 Uhr.")
    }

    // MARK: Correcting

    private func enterStudy(_ chat: InteractionOrchestrator, wrongDay: Int) {
        chat.pendingProposalJSON = #"{"type":"createEvent","title":"Studie","date":"\#(DateFormatter.isoDate.string(from: day(wrongDay)))","startHour":10,"startMinute":50,"endHour":11,"endMinute":20,"recurrence":"none"}"#
        chat.currentProposal = "Termin"
        chat.phase = .awaitingConsent
        chat.confirm()
    }

    func testCorrectionMovesTheEntryInsteadOfAddingOne() async {
        let chat = chat()
        enterStudy(chat, wrongDay: 3)
        let text = "\(weekday(2)) ist der \(numeric(2))"
        XCTAssertTrue(chat.staysLocal(text))
        await chat.process(userInput: text)
        XCTAssertEqual(chat.phase, .awaitingConsent)
        chat.confirm()
        XCTAssertEqual(all(CalendarEvent.self).count, 1)
        XCTAssertEqual(all(CalendarEvent.self)[0].startTime, day(2, 10, 50))
        XCTAssertEqual(all(CalendarEvent.self)[0].endTime, day(2, 11, 20))
        // And again, now the time.
        await chat.process(userInput: "nein, erst um 12 Uhr")
        chat.confirm()
        XCTAssertEqual(all(CalendarEvent.self).map(\.startTime), [day(2, 12)])
    }

    func testACorrectionKeepsWhatWasNotSaid() {
        let chat = chat()
        enterStudy(chat, wrongDay: 2)
        // What the model guessed: today, from nine.
        let guess = #"{"type":"createEvent","title":"Studie","correctsLast":true,"date":"\#(DateFormatter.isoDate.string(from: day(0)))","startHour":9,"startMinute":0,"endHour":12,"endMinute":0,"notes":"Raum 214"}"#
        let until = ProposalDraft(json: chat.correction(of: guess, for: "Die Studie ist doch im Raum 214 und geht bis 12 Uhr")!.json)!
        XCTAssertEqual(until.normalizedEventTimes.start, day(2, 10, 50))
        XCTAssertEqual(until.normalizedEventTimes.end, day(2, 12))
        let room = ProposalDraft(json: chat.correction(of: guess, for: "Die Studie ist im anderen Raum")!.json)!
        XCTAssertEqual(room.normalizedEventTimes.start, day(2, 10, 50))
        XCTAssertEqual(room.normalizedEventTimes.end, day(2, 11, 20))
        XCTAssertNil(chat.correction(of: #"{"type":"createEvent","title":"Friseur","date":"2030-01-01","startHour":9}"#, for: "Friseur"))
    }

    func testNamedHours() {
        XCTAssertTrue(Correction.names(hour: 12, in: "geht bis 12 Uhr"))
        XCTAssertTrue(Correction.names(hour: 16, in: "erst um vier"))
        XCTAssertTrue(Correction.names(hour: 15, in: "um halb vier"))
        XCTAssertTrue(Correction.names(hour: 10, in: "10:50-11:20"))
        XCTAssertFalse(Correction.names(hour: 9, in: "Raum 214 bis 12 Uhr"))
        XCTAssertFalse(Correction.names(hour: 2, in: "Raum 214"))
        XCTAssertFalse(Correction.names(hour: 18, in: "am 18.12."), "a date is not an hour")
    }

    func testWhatConcernsTheLastEntry() {
        for text in ["Freitag ist der 18.12.", "nein, Freitag", "nicht Samstag, sondern Freitag", "ich meinte Freitag", "doch erst um 11 Uhr", "eine Stunde später", "lösch das"] {
            XCTAssertTrue(Correction.concerns(text, title: "Studie"), text)
        }
        for text in ["Morgen Uni", "Freitag 15 Uhr Friseur", "Erinnere mich an Milch", "Danke dir", "Ja", "Wann ist Freitag?", "morgen gym"] {
            XCTAssertFalse(Correction.concerns(text, title: "Studie"), text)
        }
    }

    func testNegatedDayIsNotTheNewOne() {
        let entry = EntryTalk.Entry(subject: ChatSubject(kind: .event, id: UUID(), title: "Studie"), start: december(19).addingTimeInterval(39_000), minutes: 30)
        XCTAssertEqual(Correction.change(in: "nicht Samstag, sondern Freitag", for: entry, now: then)?.day, december(18))
        XCTAssertEqual(Correction.change(in: "Freitag, nicht Samstag", for: entry, now: then)?.day, december(18))
    }

    // MARK: Tags

    func testTagsAreNeverShown() throws {
        let raw = #"{"type":"proposal","text":"Termin Gym morgen. Um wie viel Uhr soll der Termin sein?\n[CLARIFICATION] Um wie viel Uhr soll der Termin sein?","unsure":true,"options":null,"proposal":{"type":"createEvent","title":"Gym","date":"2026-12-17","startHour":18}}"#
        let parsed = try ResponseParser().parse(InternalAssistantClient.taggedText(fromStructuredJSON: raw)!)
        XCTAssertEqual(parsed.outputType, .clarification)
        XCTAssertEqual(parsed.content, "Um wie viel Uhr soll der Termin sein?")
        let doubled = #"{"type":"proposal","text":"Termin Kino. [PROPOSAL_DATA]{\"type\":\"createEvent\"}[/PROPOSAL_DATA]","unsure":false,"options":null,"proposal":{"type":"createEvent","title":"Kino","date":"2026-12-17","startHour":20}}"#
        let second = try ResponseParser().parse(InternalAssistantClient.taggedText(fromStructuredJSON: doubled)!)
        XCTAssertEqual(second.content, "Termin Kino.")
        XCTAssertTrue(second.proposalJSON!.contains("Kino"), "the real data, not the copy in the text")
        XCTAssertEqual(try ResponseParser().parse("[INTERPRETATION] [EXPLANATION] Gut.").content, "Gut.")
    }

    // MARK: One day of a routine

    func testOneDayLeavesTheRoutineAlone() async {
        let routine = flexibleSport()
        let chat = chat()
        await chat.process(userInput: "Morgen ist Sport Routine von 17-19 Uhr, ich bin Fußball spielen")
        XCTAssertEqual(chat.currentProposal, "„Fußball“ als „Sport“ nur am \(DayWords.label(day(1))), 17:00 bis 19:00 Uhr. Die Routine selbst bleibt, wie sie ist.")
        chat.confirm()
        XCTAssertEqual(routine.durationMinutes, 60)
        XCTAssertTrue(routine.isFlexible)
        let extra = routine.occurrences.filter { cal.isDate($0.scheduledDate, inSameDayAs: day(1)) }
        XCTAssertEqual(extra.map(\.title), ["Fußball"])
        XCTAssertEqual(extra.map(\.minutes), [120])
        XCTAssertEqual(extra.map(\.scheduledDate), [day(1, 17)])
        XCTAssertTrue(routine.occurrences.filter { !cal.isDate($0.scheduledDate, inSameDayAs: day(1)) }.allSatisfy { $0.minutes == 60 && $0.title == "Sport" && !NotificationPlanner.hasTime($0) })
        _ = handler.execute(.undo)
        XCTAssertFalse(offsets(all(Routine.self)[0]).contains(1))
    }

    func testOneDayOfTheRhythmIsReplacedNotDoubled() {
        let routine = flexibleSport()
        _ = handler.execute(.planRoutineOnce(routineID: routine.id, title: "Sport", start: day(2, 18), minutes: 90))
        XCTAssertEqual(routine.occurrences.filter { cal.isDate($0.scheduledDate, inSameDayAs: day(2)) }.map(\.scheduledDate), [day(2, 18)])
    }

    func testWhatIsOneDay() {
        _ = flexibleSport()
        XCTAssertNotNil(RoutineTalk.once(in: "Sport morgen um 18 Uhr", modelContext: context))
        for text in ["Kein Sport morgen um 18 Uhr", "Sport jeden 2. Tag um 18 Uhr", "Sport ab morgen um 18 Uhr", "Morgen Kino um 18 Uhr", "Verschieb Sport morgen auf 18 Uhr", "Morgen Sport"] {
            XCTAssertNil(RoutineTalk.once(in: text, modelContext: context), text)
        }
        XCTAssertEqual(RoutineTalk.clock(in: "10:50-11:20")?.minutes, 30)
        XCTAssertEqual(RoutineTalk.clock(in: "von 22 bis 1 Uhr")?.minutes, 180)
        XCTAssertNil(RoutineTalk.clock(in: "jeden 2. Tag"))
    }

    // MARK: From a certain day

    func testRhythmStartsOnTheNamedDay() async {
        let routine = flexibleSport()
        XCTAssertEqual(Array(offsets(routine).prefix(2)), [0, 2])
        let chat = chat()
        await chat.process(userInput: "Sport ist jeden 2. Tag, aber fängt morgen am \(weekday(1)) an und dann halt wieder \(weekday(3))")
        XCTAssertEqual(chat.currentProposal?.contains("jeden 2. Tag ab \(DayWords.label(day(1))), 60 Minuten"), true, chat.currentProposal ?? "–")
        chat.confirm()
        XCTAssertEqual(Array(offsets(routine).prefix(3)), [1, 3, 5])
        _ = handler.execute(.undo)
        XCTAssertEqual(Array(offsets(all(Routine.self)[0]).prefix(2)), [0, 2])
    }

    func testStartAlsoHoldsBackOtherRhythms() {
        let routine = flexibleSport()
        let change = RoutineTalk.change(in: "Sport ab \(weekday(3)) täglich", modelContext: context)
        XCTAssertNotNil(change)
        _ = handler.execute(.updateRoutine(id: routine.id, title: "Sport", frequency: .daily, preferredTimeOfDay: nil, isFlexible: true, startDate: day(3)))
        XCTAssertEqual(Array(offsets(routine).prefix(3)), [3, 4, 5])
        // Title or length later on do not move the start.
        _ = handler.execute(.updateRoutine(id: routine.id, title: "Training", frequency: .daily, preferredTimeOfDay: nil, durationMinutes: 30))
        XCTAssertEqual(offsets(routine).first, 3)
    }

    // MARK: Turning down

    func testTurningDownChangesNothingAndSaysSo() async {
        let routine = flexibleSport()
        let before = offsets(routine)
        let chat = chat()
        await chat.process(userInput: "Sport künftig jeden 3. Tag um 17 Uhr")
        XCTAssertEqual(chat.phase, .awaitingConsent)
        chat.reject()
        XCTAssertEqual(chat.phase, .idle)
        XCTAssertNil(chat.pendingProposalJSON)
        chat.confirm()
        XCTAssertEqual(offsets(routine), before)
        XCTAssertEqual(routine.intervalDays, 2)
        XCTAssertTrue(routine.isFlexible)
        XCTAssertTrue(all(ChatMessage.self).contains { $0.content == InteractionOrchestrator.rejected })
    }
}
