#if DEBUG
import Foundation
import SwiftData

/// Example entries for looking at the app: launch with `-donna_demo YES`. Runs on an
/// in-memory database; notifications, widget and backups stay untouched.
@MainActor
enum DemoData {
    static func fill(_ context: ModelContext) {
        let h = CommandHandler(modelContext: context)
        let cal = Calendar.current
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: day, to: .now)!)!
        }
        _ = h.execute(.setSleepWindow(bedtime: at(0, 23, 30), wakeTime: at(0, 7, 30)))
        _ = h.execute(.createEvent(title: "Seminar CHI", start: at(0, 10, 15), end: at(0, 11, 45), locked: true, notes: "Raum 108"))
        _ = h.execute(.createEvent(title: "Mittag mit Jonas", start: at(0, 13), end: at(0, 14), locked: false, notes: nil))
        _ = h.execute(.createEvent(title: "Zahnarzt", start: at(1, 9, 30), end: at(1, 10, 15), locked: false, notes: nil, prepMinutes: 30))
        _ = h.execute(.createEvent(title: "Geburtstag Oma", start: at(0, 0), end: at(0, 23, 59), locked: true, notes: nil, isAnnual: true))
        _ = h.execute(.createEventSeries(title: "Fußball", start: at(2, 18), end: at(2, 20), locked: false, notes: nil, recurrence: .weekly))
        _ = h.execute(.createTask(title: "Folien abgeben", dueDate: at(0, 18), priority: .high, dueTimeIncluded: true))
        _ = h.execute(.createTask(title: "Paket zur Post bringen", dueDate: cal.startOfDay(for: .now), priority: .none))
        _ = h.execute(.createTask(title: "Miete überweisen", dueDate: cal.startOfDay(for: at(3, 12)), priority: .medium))
        _ = h.execute(.createTask(title: "Fahrrad reparieren", dueDate: nil, priority: .none))
        for (title, category, frequency, hour, minutes, days) in [
            ("Sport", RoutineCategory.sport, RoutineFrequency.custom, 17, 45, [1, 2, 3, 4, 5, 6, 7]),
            ("Lesen", .learning, .daily, 21, 20, []), ("Gym", .sport, .custom, 8, 60, [2, 5]),
        ] {
            _ = h.execute(.createRoutine(definition: RoutineDefinition(
                title: title, frequency: frequency, preferredTimeOfDay: at(0, hour), durationMinutes: minutes, category: category, weekdays: days)))
        }
        _ = h.execute(.createRoutine(definition: RoutineDefinition(title: "Wasser trinken", frequency: .daily, durationMinutes: 5, category: .nutrition)))
        // A past week, so history and check-in have something to show.
        for routine in (try? context.fetch(FetchDescriptor<Routine>())) ?? [] where routine.title != "Gym" {
            for day in 1...6 {
                let when = routine.preferredTimeOfDay.map { at(-day, cal.component(.hour, from: $0)) } ?? cal.startOfDay(for: at(-day, 0))
                let done = routine.title == "Sport" ? day == 2 : day != 3
                context.insert(RoutineOccurrence(routine: routine, scheduledDate: when, status: done ? .completed : .skipped, completedAt: done ? when : nil))
            }
        }
        try? context.save()
        DONNAUndoManager.shared.clear()
        AppRouter.shared.tab = UserDefaults.standard.string(forKey: "donna_tab").flatMap(AppTab.init(rawValue:)) ?? .donna
    }
}
#endif

#if DEBUG
import SwiftUI

/// `-donna_sheet task|routine|event|sleep`: opens an editor right away (screenshots).
struct DemoSheet: ViewModifier {
    @State private var name = UserDefaults.standard.string(forKey: "donna_sheet")

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { TestEnvironment.isDemo && name != nil }, set: { if !$0 { name = nil } })) {
            switch name {
            case "task": TaskEditorSheet()
            case "routine": RoutineEditorSheet()
            case "event": EventCreationSheet()
            default: OnboardingView()
            }
        }
    }
}
#endif
