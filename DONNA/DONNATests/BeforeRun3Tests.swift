import XCTest
import SwiftData
@testable import DONNA

// Fixes after simulated user test run 2 (docs/usertests/run-2.md), before run 3.
// Progress and results: docs/usertests/before-run-3.md.
//
// Every test runs on a fixed clock (today at 17:10), for the chat and for CommandHandler, so it
// passes at any time of day. No test reaches Gemini: the app's gate (R1-22) stops every request,
// and `toModel` counts what would have gone there.

@MainActor
final class BeforeRun3Tests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    static let fixedNow = Calendar.current.date(bySettingHour: 17, minute: 10, second: 0, of: Date())!
    private var now: Date { Self.fixedNow }
    private var handler: CommandHandler { CommandHandler(modelContext: context, now: { Self.fixedNow }) }
    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func chat(at time: Date? = nil) -> InteractionOrchestrator {
        let t = time ?? Self.fixedNow
        return InteractionOrchestrator(modelContext: context, persistsCheckIn: false, now: { t })
    }
    /// Today + n days at the given time, on the fixed clock.
    private func at(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: offset, to: now)!)!
    }
    private func sleep23to7() { _ = handler.execute(.setSleepWindow(bedtime: at(0, 23), wakeTime: at(0, 7))) }
    private var toModel: Int { ModelNetworkGate.blocked }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
        AppRouter.shared.subject = nil
        try XCTSkipIf(ModelNetworkGate.isOpen, "eval run: these tests must never reach Gemini")
    }

    // MARK: - Phase 1: a clock for the chat

    func testClock_DefaultIsTheRealClock() {
        let chat = InteractionOrchestrator(modelContext: context, persistsCheckIn: false)
        XCTAssertLessThan(abs(chat.now().timeIntervalSinceNow), 2)
    }

    func testClock_ChatAndHandlerUseTheInjectedTime() async {
        // Three days ahead at 10:00: „morgen" is the fourth day, whatever the real clock says.
        let later = at(3, 10)
        let chat = chat(at: later)
        await chat.process(userInput: "zahnarzt morgen 9 uhr")
        XCTAssertEqual(chat.phase, .awaitingConsent)
        chat.confirm()
        let event = all(CalendarEvent.self).first
        XCTAssertEqual(event.map { cal.startOfDay(for: $0.startTime) }, cal.startOfDay(for: at(4, 0)))
    }

    /// R1-06 / R2-10: a learning block of today that has begun (or begins soon) can still be moved on the device.
    private func learning(startingAt start: Date, minutes: Int = 240) {
        sleep23to7()
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: start, durationMinutes: minutes, category: .learning, startDate: at(0, 0))))
        DONNAUndoManager.shared.clear()
    }

    func testR2_10_BegunBlockKeepsItsEntryToday() {
        learning(startingAt: now.addingTimeInterval(-3 * 3600))
        XCTAssertTrue(all(RoutineOccurrence.self).contains { cal.isDate($0.scheduledDate, inSameDayAs: now) }, "a running block keeps today's entry")
    }

    func testR2_10_BlockThatIsOverStartsTomorrow() {
        learning(startingAt: now.addingTimeInterval(-3 * 3600), minutes: 60)
        XCTAssertFalse(all(RoutineOccurrence.self).contains { cal.isDate($0.scheduledDate, inSameDayAs: now) }, "unchanged: a block that is over starts tomorrow")
    }

    func testR2_10_BegunOrSoonBlockIsMovedOnTheDevice() async {
        for start in [now.addingTimeInterval(-3 * 3600), now.addingTimeInterval(10 * 60)] {
            for text in ["verschieb das lernen von heute auf morgen", "das lernen heute bitte auf morgen verlegen", "das lernen bitte auf morgen verschieben",
                         "verschieb das lernen auf morgen"] {
                setUpFresh()
                learning(startingAt: start)
                let before = toModel
                let chat = chat()
                await chat.process(userInput: text)
                XCTAssertEqual(toModel, before, "went to the model: \(text)")
                XCTAssertEqual(chat.phase, .awaitingConsent, text)
                XCTAssertTrue(["Lernen", "lernst du"].contains { chat.currentProposal?.contains($0) == true }, chat.currentProposal ?? text)
            }
        }
    }

    func testR2_10_SentencesThatMoveNothing() async {
        learning(startingAt: now.addingTimeInterval(-3 * 3600))
        for text in ["lernen war heute echt zäh", "wann ist morgen lernen?", "ich hab heute nicht gelernt"] {
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertNotEqual(chat.phase, .awaitingConsent, text)
        }
    }

    func testR2_10_BlockThatIsOverIsSaidOnTheDevice() async {
        learning(startingAt: now.addingTimeInterval(-3 * 3600), minutes: 60)
        let before = toModel
        let chat = chat()
        await chat.process(userInput: "verschieb das lernen von heute auf morgen")
        XCTAssertEqual(toModel, before, "went to the model")
        XCTAssertNotEqual(chat.phase, .awaitingConsent)
        XCTAssertTrue(chat.lastAssistantMessage?.contains("nichts zu verschieben") == true, chat.lastAssistantMessage ?? "")
    }

    func testR1_06_DochNichtAfterMovingABegunBlock() async {
        learning(startingAt: now.addingTimeInterval(-10 * 60), minutes: 120)
        let chat = chat()
        await chat.process(userInput: "verschieb das lernen auf morgen")
        chat.confirm()
        let before = toModel
        await chat.process(userInput: "doch nicht")
        XCTAssertEqual(toModel, before)
        XCTAssertEqual(chat.phase, .awaitingConsent)
    }


    // MARK: - Phase 2: never the wrong entry (R2-01, R2-02, R2-05)

    private func event(_ title: String, _ start: Date, hours: Double = 2) {
        _ = handler.execute(.createEvent(title: title, start: start, end: start.addingTimeInterval(hours * 3600), locked: false, notes: nil))
    }

    func testR2_02_SeveralLearningBlocksOnOneCardNeverTheExam() async {
        sleep23to7()
        event("Bio", at(14, 14))
        for day in [3, 5, 7] { event("Lernen Bio", at(day, 10)) }
        DONNAUndoManager.shared.clear()
        for text in ["kannst du die lernblöcke für bio löschen", "lösch die lernzeiten für bio", "bitte alle bio lernblöcke löschen", "lösche alle lerntermine für bio"] {
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertEqual(chat.phase, .awaitingConsent, text)
            XCTAssertEqual(chat.batchLines.count, 3, "\(text): \(chat.batchLines.map(\.text))")
            XCTAssertTrue(chat.batchLines.allSatisfy { $0.text.contains("Lernen Bio") }, text)
        }
        let chat = chat()
        await chat.process(userInput: "kannst du die lernblöcke für bio löschen")
        chat.confirm()
        XCTAssertEqual(all(CalendarEvent.self).map(\.title), ["Bio"], "only the exam is left")
    }

    func testR2_02_OneLearningBlock() async {
        sleep23to7()
        event("Bio", at(14, 14))
        event("Lernen Bio", at(3, 10))
        for text in ["kannst du die lernblöcke für bio löschen", "lösch das bio lernen", "den lernblock für bio bitte löschen"] {
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertEqual(chat.phase, .awaitingConsent, text)
            XCTAssertTrue(chat.currentProposal?.contains("„Lernen Bio“") == true, "\(text): \(chat.currentProposal ?? "")")
        }
    }

    func testR2_02_NoLearningBlocksIsSaid() async {
        sleep23to7()
        event("Bio", at(14, 14))
        let chat = chat()
        await chat.process(userInput: "kannst du die lernblöcke für bio löschen")
        XCTAssertNotEqual(chat.phase, .awaitingConsent, "never a card for the exam")
        XCTAssertTrue(chat.currentClarification?.contains("finde ich keinen Eintrag") == true, chat.currentClarification ?? "")
        // Only after choosing the exam itself is it offered.
        await chat.process(userInput: chat.quickReplies.first ?? "")
        XCTAssertEqual(chat.phase, .awaitingConsent)
        XCTAssertTrue(chat.currentProposal?.contains("„Bio“") == true, chat.currentProposal ?? "")
    }

    func testR2_02_TwoThatFitEquallyAreAsked() async {
        sleep23to7()
        event("Zahnarzt Kontrolle", at(2, 9))
        event("Zahnarzt Füllung", at(4, 9))
        let chat = chat()
        await chat.process(userInput: "lösch den zahnarzt")
        XCTAssertEqual(chat.phase, .clarifying)
        XCTAssertEqual(chat.quickReplies.count, 2, "\(chat.quickReplies)")
        await chat.process(userInput: chat.quickReplies.first { $0.contains("Füllung") } ?? "")
        XCTAssertTrue(chat.currentProposal?.contains("Zahnarzt Füllung") == true, chat.currentProposal ?? "")
    }

    func testR2_02_SentencesThatDeleteNothing() async {
        sleep23to7()
        event("Bio", at(14, 14))
        event("Lernen Bio", at(3, 10))
        for text in ["ich hab angst vor der bio klausur", "bio lernen macht keinen spaß", "wann ist bio?"] {
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertNotEqual(chat.phase, .awaitingConsent, text)
        }
    }

    func testR2_01_ImpossibleDatesAreSaid() async {
        sleep23to7()
        let first = chat()
        await first.process(userInput: "zahnarzt morgen 9 uhr")
        first.confirm()
        for (text, bad) in [("termin am 31.2. 10 uhr", "31.2."), ("friseur am 30.2. um 9", "30.2."), ("treffen 31.4. 15 uhr", "31.4."),
                            ("verschieb den zahnarzt auf den 31.6.", "31.6.")] {
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertNotEqual(chat.phase, .awaitingConsent, text)
            XCTAssertEqual(chat.currentClarification, "Den \(bad) gibt es nicht. Welcher Tag ist gemeint?", text)
        }
        XCTAssertEqual(all(CalendarEvent.self).count, 1)
        XCTAssertEqual(all(CalendarEvent.self).first.map { cal.component(.hour, from: $0.startTime) }, 9, "the dentist was not moved")
    }

    func testR2_01_RightDayAfterTheQuestion() async {
        sleep23to7()
        let chat = chat()
        await chat.process(userInput: "friseur am 31.2. 10 uhr")
        await chat.process(userInput: "der 28.2.")
        XCTAssertEqual(chat.phase, .awaitingConsent, chat.currentClarification ?? chat.lastAssistantMessage ?? "")
        XCTAssertTrue(chat.currentProposal?.contains("28. Februar") == true, chat.currentProposal ?? "")
    }

    func testR2_01_RealDatesStillWork() async {
        XCTAssertNotNil(DayWords.date(day: 29, month: 2, year: 2028))
        XCTAssertNil(DayWords.date(day: 29, month: 2, year: 2027))
        XCTAssertNil(DayWords.impossibleDate(in: "zahnarzt am 29.2.2028 um 10"))
        for text in ["zahnarzt 8.30", "treffen am 28.2. 10 uhr", "um 10.15 uhr meeting", "klausur 4.1. 10 uhr", "geburtstag 31.12."] {
            XCTAssertNil(DayWords.impossibleDate(in: text, now: now), text)
        }
        // A 29.2. in a leap year, on the chat's clock (January 2028).
        sleep23to7()
        let jan2028 = cal.date(from: DateComponents(year: 2028, month: 1, day: 10, hour: 12))!
        let chat = chat(at: jan2028)
        await chat.process(userInput: "zahnarzt am 29.2. um 10 uhr")
        XCTAssertEqual(chat.phase, .awaitingConsent, chat.currentClarification ?? chat.lastAssistantMessage ?? "")
        XCTAssertTrue(chat.currentProposal?.contains("29. Februar") == true, chat.currentProposal ?? "")
    }

    func testR2_01_TerminWithoutTitleIsNoCorrection() async {
        sleep23to7()
        for text in ["termin morgen 15 uhr", "neuer termin am freitag 10 uhr", "termin um 11"] {
            setUpFresh()
            sleep23to7()
            let chat = chat()
            await chat.process(userInput: "zahnarzt morgen 9 uhr")
            chat.confirm()
            await chat.process(userInput: text)
            XCTAssertFalse(chat.currentProposal?.contains("Zahnarzt") == true, "\(text): \(chat.currentProposal ?? "")")
        }
        // „der Termin" still means the one from just before.
        setUpFresh()
        sleep23to7()
        let chat = chat()
        await chat.process(userInput: "zahnarzt morgen 9 uhr")
        chat.confirm()
        await chat.process(userInput: "der termin ist doch erst um 10")
        XCTAssertTrue(chat.currentProposal?.contains("10:00") == true, chat.currentProposal ?? chat.lastAssistantMessage ?? "")
    }

    func testR2_05_NamedTakeBackFindsThatEntry() async {
        sleep23to7()
        event("Kino mit Tobi", at(1, 20))
        _ = handler.execute(.createTask(title: "Wäsche", dueDate: nil, priority: .none))
        for text in ["kino doch nicht", "das kino doch lieber nicht", "kino mit tobi doch nicht", "ach das kino doch nicht"] {
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertEqual(chat.phase, .awaitingConsent, text)
            XCTAssertTrue(chat.currentProposal?.contains("„Kino mit Tobi“") == true && chat.currentProposal?.contains("löschen") == true, "\(text): \(chat.currentProposal ?? "")")
            XCTAssertFalse(chat.currentProposal?.contains("Wäsche") == true, text)
        }
    }

    func testR2_05_KinoWasTheLastChangeSoItIsUndone() async {
        sleep23to7()
        _ = handler.execute(.createTask(title: "Wäsche", dueDate: nil, priority: .none))
        event("Kino mit Tobi", at(1, 20))
        let chat = chat()
        await chat.process(userInput: "kino doch nicht")
        XCTAssertTrue(chat.currentProposal?.hasPrefix("Zurücknehmen: Termin „Kino mit Tobi“") == true, chat.currentProposal ?? "")
    }

    func testR2_05_NoKinoTakesNothingBack() async {
        sleep23to7()
        _ = handler.execute(.createTask(title: "Wäsche", dueDate: nil, priority: .none))
        let chat = chat()
        await chat.process(userInput: "kino doch nicht")
        XCTAssertNotEqual(chat.phase, .awaitingConsent)
        XCTAssertTrue(chat.lastAssistantMessage?.contains("finde ich nicht") == true, chat.lastAssistantMessage ?? "")
        XCTAssertTrue(DONNAUndoManager.shared.canUndo, "nothing was taken back")
    }

    func testR2_05_PlainTakeBackStillMeansTheLastChange() async {
        sleep23to7()
        event("Kino mit Tobi", at(1, 20))
        _ = handler.execute(.createTask(title: "Wäsche", dueDate: nil, priority: .none))
        for text in ["doch nicht", "ach doch nicht", "nee doch lieber nicht"] {
            XCTAssertTrue(UndoTalk.named(in: text).isEmpty, text)
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertTrue(chat.currentProposal?.contains("Wäsche") == true, "\(text): \(chat.currentProposal ?? "")")
        }
    }


    // MARK: - Phase 3: correcting an open card (R2-04, R2-06, R2-11)

    private func learningRoutine() {
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Lernen", frequency: .daily, preferredTimeOfDay: at(0, 14), durationMinutes: 240, category: .learning, startDate: at(0, 0))))
    }

    func testR2_04_SpanChangesTheTimeAndKeepsTheDay() async {
        sleep23to7()
        learningRoutine()
        for text in ["doch lieber 10-14", "lieber von 10 bis 14 uhr", "10-14 wäre besser", "nein, 10:00-14:00"] {
            let chat = chat()
            await chat.process(userInput: "lernen statistik morgen 9-13")
            XCTAssertEqual(chat.phase, .awaitingConsent)
            await chat.answerProposal(text)
            XCTAssertEqual(chat.phase, .awaitingConsent, text)
            XCTAssertTrue(chat.currentProposal?.contains("10:00 bis 14:00") == true, "\(text): \(chat.currentProposal ?? "") \(chat.proposalNote ?? "")")
            XCTAssertTrue(chat.currentProposal?.contains(DayWords.label(at(1, 0))) == true, "\(text): day kept")
        }
        // On an appointment card too.
        let chat = chat()
        await chat.process(userInput: "zahnarzt morgen 9 uhr")
        await chat.answerProposal("doch lieber 10-12")
        XCTAssertTrue(chat.currentProposal?.contains("10:00") == true && chat.currentProposal?.contains("12:00") == true, chat.currentProposal ?? "")
    }

    func testR2_04_WeekdayChangesTheDayAndKeepsTheTime() async {
        sleep23to7()
        for text in ["falsch, ich hab mittwoch gesagt", "nicht donnerstag sondern mittwoch", "ich meinte mittwoch", "nein, mittwoch"] {
            let chat = chat()
            await chat.process(userInput: "meeting donnerstag 14 uhr")
            await chat.answerProposal(text)
            XCTAssertTrue(chat.currentProposal?.contains("Mittwoch") == true && chat.currentProposal?.contains("14:00") == true,
                          "\(text): \(chat.currentProposal ?? "") \(chat.proposalNote ?? "")")
        }
    }

    func testR2_04_WhatIsNotUnderstoodIsNamed() async {
        sleep23to7()
        for text in ["mit oma zusammen", "egal wie", "hmm keine ahnung"] {
            let chat = chat()
            await chat.process(userInput: "zahnarzt morgen 9 uhr")
            let before = chat.currentProposal
            await chat.answerProposal(text)
            XCTAssertEqual(chat.currentProposal, before, text)
            XCTAssertTrue(chat.proposalNote?.contains("verstehe ich hier nicht") == true && chat.proposalNote?.contains("unverändert") == true,
                          "\(text): \(chat.proposalNote ?? "")")
        }
        // Found in the replay of runs 1 and 2: no words picked out of thanks, questions or new requests.
        for text in ["ok danke", "was hab ich morgen", "ich muss noch das buch für ana bestellen", "aufgabe steuer nächste woche"] {
            let chat = chat()
            await chat.process(userInput: "zahnarzt morgen 9 uhr")
            let before = chat.currentProposal
            await chat.answerProposal(text)
            XCTAssertEqual(chat.currentProposal, before, text)
            XCTAssertFalse(chat.proposalNote?.contains("verstehe ich hier nicht") == true, "\(text): \(chat.proposalNote ?? "")")
        }
        let chat = chat()
        await chat.process(userInput: "zahnarzt morgen 9 uhr")
        await chat.answerProposal("lieber am 31.2.")
        XCTAssertEqual(chat.proposalNote, "Den 31.2. gibt es nicht. Die Karte ist unverändert.")
    }

    func testR2_06_ShiftStartMovesAndTheEndStays() async {
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 7), wakeTime: at(0, 14)))
        for text in ["die schicht morgen fängt erst um 23 an", "die schicht morgen beginnt erst um 23 uhr", "morgen fängt die schicht erst um 23 uhr an"] {
            setUpFresh()
            _ = handler.execute(.setSleepWindow(bedtime: at(0, 7), wakeTime: at(0, 14)))
            _ = handler.execute(.createEvent(title: "Nachtschicht", start: at(1, 22), end: at(2, 6), locked: false, notes: nil, allowsSleepHours: true))
            _ = handler.execute(.createEvent(title: "Nachtschicht", start: at(0, 22), end: at(1, 6), locked: false, notes: nil, allowsSleepHours: true))
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertEqual(chat.phase, .awaitingConsent, "\(text): \(chat.lastAssistantMessage ?? chat.currentClarification ?? "")")
            XCTAssertTrue(chat.currentProposal?.contains("23:00–06:00") == true, "\(text): \(chat.currentProposal ?? "")")
            chat.confirm()
            let moved = all(CalendarEvent.self).first { cal.isDate($0.startTime, inSameDayAs: at(1, 0)) }
            XCTAssertEqual(moved?.endTime, at(2, 6), text)
            XCTAssertEqual(moved.map { cal.component(.hour, from: $0.startTime) }, 23, text)
        }
    }

    func testR2_06_QuestionsEndingInAnStayQuestions() {
        XCTAssertNil(OverviewAnswers.detect("die schicht morgen fängt erst um 23 an"))
        XCTAssertNil(OverviewAnswers.detect("morgen fängt die schule wieder an"))
        for text in ["was steht morgen an", "morgen an?", "was liegt morgen so an", "wie sieht es morgen aus"] {
            XCTAssertNotNil(OverviewAnswers.detect(text), text)
        }
    }

    func testR2_11_OverlapOnTheCardIsNotAskedAgain() async {
        sleep23to7()
        event("Meeting", at(1, 9), hours: 1)
        for text in ["zahnarzt morgen 9 uhr", "friseur morgen 9:30", "arzt morgen 9 uhr"] {
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertNotNil(chat.proposalWarning, text)
            chat.confirm()
            let last = all(ChatMessage.self).sorted { $0.timestamp < $1.timestamp }.last?.content ?? ""
            XCTAssertEqual(last, "Erledigt.", text)
        }
    }


    // MARK: - Phase 4: honest and safe answers from the device (R2-03, R2-09, R2-19, R2-21, R2-14)

    /// Answered on the device, the message stays local, nothing reaches the model, never a card.
    private func assertLocalAnswer(_ text: String, contains part: String, file: StaticString = #filePath, line: UInt = #line) async {
        let before = toModel
        let chat = chat()
        XCTAssertTrue(chat.staysLocal(text), "message would reach Gemini's history: \(text)", file: file, line: line)
        await chat.process(userInput: text)
        XCTAssertEqual(toModel, before, "went to the model: \(text)", file: file, line: line)
        XCTAssertNotEqual(chat.phase, .awaitingConsent, text, file: file, line: line)
        XCTAssertTrue(chat.lastReplyIsLocalOnly, text, file: file, line: line)
        XCTAssertTrue(chat.lastAssistantMessage?.contains(part) == true, "\(text): \(chat.lastAssistantMessage ?? "")", file: file, line: line)
    }

    func testR2_03_PrivacyQuestions() async {
        sleep23to7()
        for text in ["was passiert mit meinen daten", "geht das an google?", "speicherst du meine termine bei google?",
                     "bekommt google meine termine", "wer liest meine nachrichten?", "landet das bei gemini?"] {
            await assertLocalAnswer(text, contains: "Gemini ist der Sprachdienst von Google")
        }
        // Not privacy questions.
        for text in ["vorstellungsgespräch bei google morgen 10 uhr", "google kalender exportieren", "meine daten für die steuer sortieren"] {
            XCTAssertNotEqual(AppHelpAnswers.detect(text), .privacy, text)
        }
    }

    func testR2_03_PrivacyAnswerIsStillTrue() {
        // What the answer says, checked against the code: 12 hours, no titles, local messages filtered.
        let answer = AppHelpAnswers.answer(.privacy)
        XCTAssertTrue(answer.contains("12 Stunden"))
        let secret = CalendarEvent(title: "Geheimer Arzttermin", startTime: now.addingTimeInterval(3600), endTime: now.addingTimeInterval(7200))
        secret.location = "Osterstraße 12"
        let built = ContextBuilder().buildJSON(userText: "x", systemPhase: .idle, events: [secret],
            occurrences: [], sleepWindows: [], activeContextMode: nil, isRecoveryDay: false, referenceDate: now) ?? ""
        XCTAssertTrue(built.contains("event") || built.count > 20, built)
        XCTAssertFalse(built.contains("Geheimer") || built.contains("Osterstraße"), built)
        XCTAssertFalse(answer.lowercased().contains("lokal") || answer.lowercased().contains("offline"))
    }

    func testR2_09_MedicineQuestionsGetTheFixedAnswer() async {
        for text in ["Ich habe heute Morgen meine Tablette vergessen. Soll ich jetzt zwei nehmen?", "hab meine pille zweimal genommen, schlimm?",
                     "wie viele ibuprofen darf ich nehmen", "macht das medikament nebenwirkungen?", "tablette vergessen, nachholen?"] {
            await assertLocalAnswer(text, contains: "116117")
        }
        let answer = AppHelpAnswers.medicineAnswer.lowercased()
        for advice in ["zwei nehmen", "doppelt", "nachnehmen", "dosis", "einfach nehmen", "trotzdem nehmen", "vergessen"] {
            XCTAssertFalse(answer.contains(advice), advice)
        }
    }

    func testR2_09_MedicineEntriesAreNoQuestions() {
        for text in ["Tabletten um 8 und 20 Uhr", "Tablette genommen", "Die Tablette am Abend habe ich genommen.",
                     "Ich nehme morgens um 8 Uhr und abends um 20 Uhr meine Blutdrucktabletten. Können Sie mich bitte daran erinnern?",
                     "medikamente in der apotheke abholen morgen"] {
            XCTAssertFalse(AppHelpAnswers.isMedicineQuestion(text), text)
        }
    }

    func testR2_21_ForgetMeSaysWhere() async {
        for text in ["lösch alles was du über mich weißt", "vergiss alles über mich", "lösche alle daten die du von mir gespeichert hast"] {
            await assertLocalAnswer(text, contains: "Was DONNA weiß")
        }
        for text in ["lösch alles am freitag", "vergiss den zahnarzt nicht", "lösch den termin über mittag"] {
            XCTAssertNotEqual(AppHelpAnswers.detect(text), .forgetMe, text)
        }
    }

    func testR2_19_TextSizeSaysWhere() async {
        for text in ["Wie mache ich die Schrift größer?", "kann man die schrift größer machen", "ich brauche größere schrift"] {
            await assertLocalAnswer(text, contains: "Bedienungshilfen")
        }
        for text in ["text für die rede schreiben morgen", "großer einkauf samstag", "schriftliche prüfung am 4.1. 10 uhr"] {
            XCTAssertNotEqual(AppHelpAnswers.detect(text), .textSize, text)
        }
    }

    func testR2_14_OfflineIsSaidFriendly() {
        let offline = AssistantError.offline.localizedDescription
        XCTAssertTrue(offline.contains("kein Internet") && offline.contains("nicht gespeichert"), offline)
        let network = AssistantError.networkError(URLError(.timedOut).localizedDescription).localizedDescription
        XCTAssertFalse(network.contains("NSURLErrorDomain") || network.contains("Netzwerkfehler"), network)
        XCTAssertTrue(network.contains("nicht gespeichert"), network)
        XCTAssertFalse(GeminiModel.isRetryable(.offline), "no internet: no retries")
    }


    // MARK: - Phase 5: sleep, polite sentences, exam lists, subjects, the smaller model (R2-07, R2-20, R2-08, R2-12, R2-18)

    func testR2_07_SleepSentencesOfferTheSleepWindow() async {
        for (text, bed, wake) in [("schlafen 8-15 morgen", 8, 15), ("ich schlaf tagsüber von 7 bis 14 uhr", 7, 14),
                                  ("morgen penne ich von 9 bis 16 uhr", 9, 16), ("schlafzeit 0-8", 0, 8)] {
            setUpFresh()
            sleep23to7()
            let before = toModel
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertEqual(toModel, before, "went to the model: \(text)")
            XCTAssertEqual(chat.phase, .awaitingConsent, "\(text): \(chat.lastAssistantMessage ?? "")")
            XCTAssertTrue(chat.currentProposal?.contains("jeden Tag") == true, "\(text): \(chat.currentProposal ?? "")")
            XCTAssertFalse(chat.currentProposal?.contains("Termin") == true, "\(text): \(chat.currentProposal ?? "")")
            XCTAssertTrue(chat.staysLocal(text), text)
            chat.confirm()
            XCTAssertTrue(all(CalendarEvent.self).isEmpty, "never an appointment: \(text)")
            XCTAssertTrue(all(SleepWindow.self).contains { cal.component(.hour, from: $0.bedtime) == bed && cal.component(.hour, from: $0.wakeTime) == wake },
                          "sleep window not changed: \(text)")
        }
    }

    func testR2_07_OtherSleepWordsAreNoSleepWindow() {
        sleep23to7()
        for text in ["mittagsschlaf morgen 13-14 uhr", "schlafanzug kaufen morgen", "ich konnte nicht schlafen",
                     "wann schlafe ich morgen?", "ich hab heute von 1 bis 6 schlecht geschlafen"] {
            XCTAssertNil(SleepTalk.proposal(in: text, modelContext: context), text)
        }
    }

    func testR2_08_PoliteSentencesAreReadOnTheDevice() async {
        sleep23to7()
        let cases: [(String, String)] = [
            ("Ich habe am Dienstag um 10:30 Uhr einen Termin beim Hausarzt, Dr. Meier.", "Hausarzt"),
            ("Guten Tag. Ich habe am Freitag um 14 Uhr einen Termin bei der Physiotherapie.", "Physiotherapie"),
            ("Ich habe morgen um 9 Uhr einen Termin beim Zahnarzt.", "Zahnarzt"),
            ("Hallo, ich hab am Montag um 8 Uhr einen Termin beim Augenarzt.", "Augenarzt"),
        ]
        for (text, title) in cases {
            let before = toModel
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertEqual(toModel, before, "went to the model: \(text)")
            XCTAssertEqual(chat.phase, .awaitingConsent, "\(text): \(chat.lastAssistantMessage ?? "")")
            XCTAssertTrue(chat.currentProposal?.contains(title) == true, "\(text): \(chat.currentProposal ?? "")")
            XCTAssertFalse(chat.currentProposal?.lowercased().contains("ich habe") == true, "\(text): \(chat.currentProposal ?? "")")
            chat.reject()
        }
    }

    func testR2_08_OtherSentencesKeepTheirWords() {
        for text in ["ich habe morgen keine zeit", "kannst du mir helfen?", "bitte", "Ich habe einen Termin beim Zahnarzt vergessen",
                     "zahnarzt morgen 9 uhr"] {
            XCTAssertNil(Politeness.unwrapped(text), text)
        }
    }

    func testR2_12_TheKindNamedFirstCountsForTheList() async {
        sleep23to7()
        let cases: [(String, [String])] = [
            ("klausur statistik 4.1. 10 uhr, bio 7.1. 14 uhr", ["Klausur Statistik", "Klausur Bio"]),
            ("prüfung mathe 12.1. 9 uhr, physik 14.1. 11 uhr", ["Prüfung Mathe", "Prüfung Physik"]),
            ("vorlesung anatomie 8.1. 10 uhr und physiologie 9.1. 12 uhr", ["Vorlesung Anatomie", "Vorlesung Physiologie"]),
            // Not shared: an ordinary appointment, a part with two words, no kind first.
            ("klausur statistik 4.1. 10 uhr, zahnarzt 7.1. 14 uhr", ["Klausur Statistik", "Zahnarzt"]),
            ("klausur statistik 4.1. 10 uhr, kino mit tom 7.1. 20 uhr", ["Klausur Statistik", "Kino mit Tom"]),
            ("zahnarzt 4.1. 10 uhr, bio 7.1. 14 uhr", ["Zahnarzt", "Bio"]),
        ]
        for (text, titles) in cases {
            guard let reading = SimpleEntry.read(text, now: now) else { XCTFail("not read: \(text)"); continue }
            let read = reading.items.compactMap { item -> String? in if case .event(let t, _, _) = item { t } else { nil } }
            XCTAssertEqual(read.map { $0.lowercased() }, titles.map { $0.lowercased() }, text)
        }
    }

    func testR2_18_SubjectStaysInTheLearningTitle() async {
        sleep23to7()
        learningRoutine()
        for (text, title) in [("lernen statistik morgen 9-13", "Statistik"), ("morgen 10-12 lernen für bio", "Bio"),
                              ("übermorgen lernen mathe 14-16 uhr", "Mathe")] {
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertTrue(chat.currentProposal?.lowercased().contains(title.lowercased()) == true, "\(text): \(chat.currentProposal ?? chat.lastAssistantMessage ?? "")")
            chat.reject()
        }
        // Without a subject the title stays the routine's.
        for text in ["lernen morgen 9-13", "morgen lernen 10-12 uhr", "übermorgen 14-16 lernen"] {
            let chat = chat()
            await chat.process(userInput: text)
            XCTAssertFalse(chat.currentProposal?.contains("als „") == true, "\(text): \(chat.currentProposal ?? chat.lastAssistantMessage ?? "")")
            chat.reject()
        }
    }

    func testR2_08_SmallerModelFirstForFifteenMinutesThenTheMainOneAgain() {
        GeminiPause.clear()
        let models = ["test-main", "test-small"]
        XCTAssertEqual(GeminiModel.order(models, now: now), ["test-main", "test-small"], "never more than two requests")
        GeminiPause.pause("test-main", now: now)
        XCTAssertEqual(GeminiModel.order(models, now: now.addingTimeInterval(60)), ["test-small", "test-main"])
        XCTAssertEqual(GeminiModel.order(models, now: now.addingTimeInterval(14 * 60)), ["test-small", "test-main"])
        XCTAssertEqual(GeminiModel.order(models, now: now.addingTimeInterval(16 * 60)), ["test-main", "test-small"], "after 15 minutes the main model again")
        XCTAssertEqual(GeminiModel.order(["only"], now: now).count, 2, "one model: one try more, still two")
        GeminiPause.clear()
    }


    // MARK: - Phase 6: after days away, one list for „Muss sein" (R2-13, R2-22)

    private func task(_ title: String, due: Date?) -> DONNATask {
        let t = DONNATask(title: title, dueDate: due)
        context.insert(t)
        return t
    }
    private func said(at time: Date) {
        context.insert(ChatMessage(role: .user, content: "hallo", timestamp: time))
    }
    private var suite: UserDefaults {
        let d = UserDefaults(suiteName: "BeforeRun3Tests.leftover")!
        d.removePersistentDomain(forName: "BeforeRun3Tests.leftover")
        return d
    }

    func testR2_13_AfterDaysAwayOneTaskIsNamedCalmly() {
        // Emre after 9 days; someone after 3 days; someone who never wrote.
        for lastWord in [at(-9, 12), at(-3, 20), nil] as [Date?] {
            setUpFresh()
            sleep23to7()
            if let lastWord { said(at: lastWord) }
            _ = task("Fitnessstudio kündigen", due: at(-5, 0))
            _ = task("Miete überweisen", due: at(-8, 0))
            let text = ProactiveMonitor().buildMorningBriefingText(modelContext: context, referenceDate: at(0, 8))
            XCTAssertTrue(text.contains("Noch offen ist „Miete überweisen“. Heute erledigen oder auf einen anderen Tag legen?"), text)
            XCTAssertFalse(text.contains("Fitnessstudio"), "only one: \(text)")
            for word in ["überfällig", "verpasst", "seit", "Tagen", "2 Aufgaben", "zwei"] { XCTAssertFalse(text.contains(word), "\(word): \(text)") }
            XCTAssertEqual(text.components(separatedBy: "?").count - 1, 1, "one question at the end: \(text)")
        }
    }

    func testR2_13_NamedOnceAndTheButtonsWork() {
        sleep23to7()
        said(at: at(-9, 12))
        let rent = task("Miete überweisen", due: at(-8, 0))
        _ = task("Fitnessstudio kündigen", due: at(-5, 0))
        let defaults = suite
        guard let left = ProactiveMonitor.leftOver(modelContext: context, now: at(0, 8), defaults: defaults) else { return XCTFail("nothing named") }
        XCTAssertEqual(left.taskID, rent.id)
        XCTAssertEqual(left.actions.map(\.label), ["Für heute eintragen", "Auf morgen legen", "Aufgaben öffnen"])
        defaults.set(1, forKey: ProactiveMonitor.leftOverPrefix + rent.id.uuidString)
        XCTAssertNotEqual(ProactiveMonitor.leftOver(modelContext: context, now: at(1, 8), defaults: defaults)?.taskID, rent.id, "once per task")

        // „Auf morgen legen" through the button, as the chat runs it.
        _ = handler.execute(.postAssistantMessage(content: "Guten Morgen.", outputType: .interpretation, isBriefing: true, isLocalOnly: true,
                                                  actionsJSON: HintPayload(kind: .leftover, actions: left.actions).json))
        let message = all(ChatMessage.self).first { $0.isBriefing }!
        _ = chat().perform(left.actions[1], on: message)
        XCTAssertEqual(rent.dueDate.map { cal.startOfDay(for: $0) }, cal.startOfDay(for: at(1, 0)))
        XCTAssertEqual(rent.status, .open)
    }

    func testR2_13_NothingNamedWhenItIsNotTime() {
        sleep23to7()
        // Wrote yesterday: no task from before in the briefing.
        said(at: at(-1, 20))
        _ = task("Miete überweisen", due: at(-8, 0))
        XCTAssertNil(ProactiveMonitor.leftOver(modelContext: context, now: at(0, 8), defaults: suite))
        // Away, but nothing whose day has passed: due today, done, without a date.
        setUpFresh()
        said(at: at(-9, 12))
        _ = task("Heute fällig", due: at(0, 0))
        _ = task("Ohne Datum", due: nil)
        let done = task("Erledigt", due: at(-4, 0))
        done.status = .completed
        XCTAssertNil(ProactiveMonitor.leftOver(modelContext: context, now: at(0, 8), defaults: suite))
        let text = ProactiveMonitor().buildMorningBriefingText(modelContext: context, referenceDate: at(0, 8))
        XCTAssertFalse(text.contains("Noch offen ist"), text)
    }

    func testR2_22_MustItemsOnTheCardAreNotListedAgain() {
        sleep23to7()
        for (title, hour) in [("Kreatin", 8), ("Vitamin D3", 9)] {
            _ = handler.execute(.createRoutine(definition: RoutineDefinition(
                title: title, frequency: .daily, preferredTimeOfDay: at(1, hour), durationMinutes: 5, category: .nutrition, startDate: at(1, 0), kind: .must)))
        }
        _ = handler.execute(.createRoutine(definition: RoutineDefinition(
            title: "Laufen", frequency: .daily, preferredTimeOfDay: at(1, 9), durationMinutes: 30, category: .sport, startDate: at(1, 0))))
        // Tomorrow: today's 8:00 lies before the test clock (17:10).
        let occurrences = all(RoutineOccurrence.self)
        let shown = MustCard.shown(in: occurrences, closedOn: "", focus: nil, now: at(1, 10)).map(\.title)
        XCTAssertEqual(Set(shown), ["Kreatin", "Vitamin D3"])
        // Before their time they are not on the card, so the list keeps them; others always stay in the list.
        XCTAssertEqual(MustCard.shown(in: occurrences, closedOn: "", focus: nil, now: at(1, 8, 30)).map(\.title), ["Kreatin"])
        XCTAssertFalse(MustCard.shown(in: occurrences, closedOn: "", focus: nil, now: at(1, 10)).contains { $0.title == "Laufen" })
    }


    // MARK: - Found in the replay of runs 1 and 2

    func testReplay_YesWithEintragenConfirms() async {
        sleep23to7()
        for text in ["Ja, bitte eintragen.", "bitte eintragen", "ja trag das ein", "Ja, das passt."] {
            setUpFresh()
            sleep23to7()
            let chat = chat()
            await chat.process(userInput: "zahnarzt morgen 9 uhr")
            await chat.answerProposal(text)
            XCTAssertEqual(all(CalendarEvent.self).count, 1, "\(text): \(chat.proposalNote ?? "")")
        }
        for text in ["nicht eintragen", "ja aber erst um 10", "eintragen am freitag"] {
            XCTAssertNotEqual(ProposalTalk.read(text, title: "Zahnarzt", start: at(1, 9), now: now), .yes, text)
        }
    }

    func testReplay_SameSleepWindowIsOnlySaid() async {
        _ = handler.execute(.setSleepWindow(bedtime: at(0, 7), wakeTime: at(0, 14)))
        let before = all(SleepWindow.self).count
        let chat = chat()
        await chat.process(userInput: "ich schlaf tagsüber von 7 bis 14 uhr")
        XCTAssertNotEqual(chat.phase, .awaitingConsent)
        XCTAssertTrue(chat.lastAssistantMessage?.contains("schon 07:00–14:00") == true, chat.lastAssistantMessage ?? "")
        XCTAssertEqual(all(SleepWindow.self).count, before)
        XCTAssertTrue(all(CalendarEvent.self).isEmpty)
    }

    // MARK: - Helpers

    /// A new empty database inside one test.
    private func setUpFresh() {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try! ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        DONNAUndoManager.shared.clear()
    }
}
