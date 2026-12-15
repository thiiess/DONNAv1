import XCTest
import SwiftData
@testable import DONNA

@MainActor
final class BackupTests: XCTestCase {

    private var containers: [ModelContainer] = []

    private func makeContext() throws -> ModelContext {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        // Named: two unnamed in-memory stores would share one database.
        let c = try ModelContainer(for: schema, configurations: [ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true)])
        containers.append(c)
        return c.mainContext
    }

    private func fill(_ context: ModelContext) {
        let h = CommandHandler(modelContext: context)
        let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date().addingTimeInterval(86_400))!
        _ = h.execute(.createEvent(title: "Zahnarzt", start: noon, end: noon.addingTimeInterval(3600), locked: true, notes: "Röntgen"))
        _ = h.execute(.createTask(title: "Miete", dueDate: noon, priority: .high, dueTimeIncluded: true))
        _ = h.execute(.createRoutine(definition: RoutineDefinition(title: "Gym", frequency: .custom, preferredTimeOfDay: noon, durationMinutes: 45, category: .sport, weekdays: [2, 4])))
        _ = h.execute(.setSleepWindow(bedtime: noon, wakeTime: noon.addingTimeInterval(3600)))
        _ = h.execute(.rememberNotes([MemoryNote(kind: .helped, answer: "Kaffee", text: "Geholfen hat: Kaffee")]))
    }

    private func all<T: PersistentModel>(_ type: T.Type, _ c: ModelContext) -> [T] { (try? c.fetch(FetchDescriptor<T>())) ?? [] }

    func testRoundTripToAnotherDevice() throws {
        let mac = try makeContext(), phone = try makeContext()
        fill(mac)
        let file = try DONNABackup(modelContext: mac).data()
        let result = CommandHandler(modelContext: phone).execute(.importBackup(try .read(file), replace: true))
        guard case .success = result else { return XCTFail("\(result)") }

        let event = try XCTUnwrap(all(CalendarEvent.self, phone).first)
        XCTAssertEqual(event.title, "Zahnarzt")
        XCTAssertEqual(event.startTime, all(CalendarEvent.self, mac)[0].startTime)
        XCTAssertTrue(all(DONNATask.self, phone)[0].dueTimeIncluded)
        let routine = try XCTUnwrap(all(Routine.self, phone).first)
        XCTAssertEqual(routine.weekdays, [2, 4])
        XCTAssertEqual(routine.occurrences.count, all(RoutineOccurrence.self, mac).count)
        XCTAssertEqual(all(SleepWindow.self, phone).count, 1)
        XCTAssertEqual(MemoryNote.all(in: phone).map(\.answer), ["Kaffee"])
    }

    func testAddingTwiceDuplicatesNothingAndKeepsLocalEntries() throws {
        let mac = try makeContext(), phone = try makeContext()
        fill(mac)
        let h = CommandHandler(modelContext: phone)
        _ = h.execute(.createTask(title: "Nur hier", dueDate: nil, priority: .none))
        let backup = DONNABackup(modelContext: mac)
        _ = h.execute(.importBackup(backup, replace: false))
        _ = h.execute(.importBackup(backup, replace: false))
        XCTAssertEqual(Set(all(DONNATask.self, phone).map(\.title)), ["Miete", "Nur hier"])
        XCTAssertEqual(all(DONNATask.self, phone).count, 2)
        XCTAssertEqual(all(CalendarEvent.self, phone).count, 1)
        _ = h.execute(.importBackup(backup, replace: true))
        XCTAssertEqual(all(DONNATask.self, phone).map(\.title), ["Miete"])
    }

    func testDailyCopyKeepsTwoWeeksAndNeverStoresNothing() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "donna-\(UUID())", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = try makeContext()
        XCTAssertNil(BackupStore.saveDaily(modelContext: context, to: folder))
        fill(context)
        for day in 0..<20 { BackupStore.saveDaily(modelContext: context, to: folder, now: Date().addingTimeInterval(Double(day) * 86_400)) }
        XCTAssertEqual(BackupStore.files(in: folder).count, BackupStore.keep)
        XCTAssertNil(BackupStore.saveDaily(modelContext: context, to: folder, now: Date().addingTimeInterval(19 * 86_400)), "one per day")
        XCTAssertEqual(try DONNABackup.read(contentsOf: BackupStore.files(in: folder)[0]).tasks.count, 1)
    }

    func testForeignFileIsRejected() {
        XCTAssertThrowsError(try DONNABackup.read(Data("{\"hallo\":1}".utf8)))
    }

    // MARK: Annual events and sleep

    func testBirthdayReturnsEveryYear() {
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date { Calendar.current.date(from: DateComponents(year: y, month: m, day: d))! }
        let birthday = CalendarEvent(title: "Geburtstag", startTime: day(2026, 3, 15), endTime: day(2026, 3, 15), isAnnual: true)
        XCTAssertTrue(birthday.occurs(on: day(2026, 3, 15)))
        XCTAssertTrue(birthday.occurs(on: day(2031, 3, 15)))
        XCTAssertFalse(birthday.occurs(on: day(2031, 3, 16)))
        XCTAssertFalse(birthday.occurs(on: day(2025, 3, 15)), "not before it was entered")
        let leap = CalendarEvent(title: "Schalttag", startTime: day(2028, 2, 29), endTime: day(2028, 2, 29), isAnnual: true)
        XCTAssertTrue(leap.occurs(on: day(2029, 2, 28)))
        XCTAssertFalse(leap.occurs(on: day(2032, 2, 28)))
    }

    func testNewestSleepSettingWinsAndCanBeSwitchedOff() throws {
        let context = try makeContext()
        let h = CommandHandler(modelContext: context)
        func clock(_ hour: Int) -> Date { Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date())! }
        let late = clock(23).addingTimeInterval(86_400)
        func blocked() -> Bool {
            ConflictDetector().checkTimedEvent(start: late, end: late.addingTimeInterval(1800), against: [], sleepWindows: all(SleepWindow.self, context)).blockReason != nil
        }
        _ = h.execute(.setSleepWindow(bedtime: clock(22), wakeTime: clock(7)))
        XCTAssertTrue(blocked())
        _ = h.execute(.setSleepWindow(bedtime: clock(1), wakeTime: clock(8)))
        XCTAssertFalse(blocked())
        _ = h.execute(.setSleepWindow(bedtime: clock(22), wakeTime: clock(7), isProtected: false))
        XCTAssertFalse(blocked())
    }
}
