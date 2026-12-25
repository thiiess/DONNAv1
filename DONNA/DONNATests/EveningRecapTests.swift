import XCTest
import SwiftData
@testable import DONNA

/// Every routine is asked about, the evening looks back, the week picks up the reasons.
@MainActor
final class EveningRecapTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private let cal = Calendar.current
    private var handler: CommandHandler { CommandHandler(modelContext: context) }
    private let evening = NotificationSettings(evening: DateComponents(hour: 20, minute: 30), followUps: true)
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: day, to: Date())!)!
    }

    override func setUp() async throws {
        let schema = Schema([
            DONNATask.self, CalendarEvent.self, Routine.self, RoutineOccurrence.self,
            SleepWindow.self, Preference.self, LearnedProfile.self, ChatMessage.self, ContextMode.self,
        ])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
    }

    @discardableResult
    private func add(_ title: String, at date: Date, hasTime: Bool = true, _ status: OccurrenceStatus = .scheduled, reason: String? = nil) -> RoutineOccurrence {
        let routine = ((try? context.fetch(FetchDescriptor<Routine>())) ?? []).first { $0.title == title }
            ?? { let r = Routine(title: title, frequency: .daily, preferredTimeOfDay: hasTime ? date : nil, durationMinutes: 30); context.insert(r); return r }()
        let occ = RoutineOccurrence(routine: routine, scheduledDate: hasTime ? date : cal.startOfDay(for: date), status: status, completedAt: status == .completed ? date : nil, skippedReason: reason)
        context.insert(occ)
        try? context.save()
        return occ
    }
    private func recap(_ occurrences: [RoutineOccurrence], closedOn: String = "", settings: NotificationSettings? = nil, now: Date) -> EveningRecap? {
        EveningRecap.current(in: occurrences, closedOn: closedOn, settings: settings ?? evening, now: now)
    }

    func testRecapSortsTheDay() {
        let all = [add("Pflege", at: at(0, 8), .completed), add("Lernen", at: at(0, 0), hasTime: false), add("Fußball", at: at(0, 17)),
                   add("Lesen", at: at(0, 21)), add("Yoga", at: at(0, 9), .skipped), add("Gestern", at: at(-1, 9))]
        XCTAssertNil(recap(all, now: at(0, 20)), "not before the evening")
        let seen = recap(all, now: at(0, 20, 45))
        XCTAssertEqual(seen?.done.map(\.title), ["Pflege"])
        XCTAssertEqual(seen?.open.map(\.title), ["Lernen", "Fußball"])
        XCTAssertEqual(seen?.later.map(\.title), ["Lesen"])
        XCTAssertEqual(seen?.text, "Heute erledigt: Pflege.")
        XCTAssertNil(recap(all, closedOn: DateFormatter.isoDate.string(from: at(0, 12)), now: at(0, 21)))
        XCTAssertNotNil(recap(all, closedOn: DateFormatter.isoDate.string(from: at(-1, 12)), now: at(0, 21)))
        XCTAssertNil(recap(all, settings: NotificationSettings(), now: at(0, 21)), "switched off")
        XCTAssertNil(recap([], now: at(0, 21)))
    }

    func testEveningNotificationSaysWhatIsOpen() {
        add("Pflege", at: at(1, 8), .completed); add("Lernen", at: at(1, 10), .completed); let open = add("Sport", at: at(1, 17))
        func body() -> String { NotificationPlanner.plan(modelContext: context, settings: evening, now: at(1, 18)).first { $0.id.hasPrefix("evening_") }!.body }
        XCTAssertTrue(body().hasPrefix("2 Sterne für heute. „Sport“ wartet im Abendrückblick. Morgen"), body())
        let later = add("Lesen", at: at(1, 22))
        XCTAssertTrue(body().hasPrefix("2 Sterne für heute. „Lesen“ um 22:00 steht noch an. Morgen"), body())
        _ = handler.execute(.completeOccurrence(id: later.id))
        _ = handler.execute(.completeOccurrence(id: open.id))
        XCTAssertTrue(body().hasPrefix("4 Sterne für heute. Morgen"), body())
    }

    func testEveningAndWeekAreOnUntilSwitchedOff() {
        let defaults = UserDefaults(suiteName: "RecapTests")!
        defaults.removePersistentDomain(forName: "RecapTests")
        XCTAssertNotNil(NotificationSettings(defaults: defaults).evening)
        defaults.set(false, forKey: NotificationSettings.eveningEnabledKey)
        XCTAssertNil(NotificationSettings(defaults: defaults).evening)
    }

    func testReasonsReachTheCheckIn() {
        for day in [-6, -5, -4] { _ = handler.execute(.skipOccurrence(id: add("Sport", at: at(day, 9)).id, reason: day == -4 ? "Vergessen" : "Keine Zeit")) }
        add("Sport", at: at(-3, 9), .completed)
        add("Sport", at: at(-2, 9), .skipped, reason: CommandHandler.recoverySkipReason)
        let start = WeeklyCheckIn.start(modelContext: context)
        let next = WeeklyCheckIn.answer("Feste Zeiten", state: start.state!, modelContext: context)
        XCTAssertTrue(next.text.contains("Sport war diese Woche einmal dran. Notiert hast du: Keine Zeit, Vergessen."), next.text)
        XCTAssertEqual(next.quickReplies.first, "Keine Zeit")
        XCTAssertEqual(next.quickReplies.filter { $0 == "Vergessen" }.count, 1)
        XCTAssertEqual(WeeklyCheckIn.reason(in: "Keine Zeit"), .time)
    }

    func testWeeklySummaryCountsStars() {
        // Within the current ISO week, whatever day it is.
        var iso = Calendar(identifier: .iso8601); iso.timeZone = .current
        let monday = iso.dateInterval(of: .weekOfYear, for: Date())!.start
        func weekday(_ n: Int) -> Date { cal.date(byAdding: DateComponents(day: n, hour: 9), to: monday)! }
        add("Sport", at: weekday(0), .completed); add("Sport", at: weekday(1), .completed)
        add("Sport", at: weekday(2), .skipped, reason: "Keine Kraft"); add("Sport", at: weekday(3), .skipped, reason: "Keine Kraft")
        let text = ProactiveMonitor().buildWeeklySummaryText(modelContext: context, referenceDate: weekday(6))
        XCTAssertTrue(text.contains("Geschafft: Sport 2-mal, zusammen"), text)
        XCTAssertTrue(text.contains("Das sind 2 Sterne am Himmel. Dazwischen kam am häufigsten: Keine Kraft."), text)
        XCTAssertFalse(text.contains("von 4"), text)
    }
}
