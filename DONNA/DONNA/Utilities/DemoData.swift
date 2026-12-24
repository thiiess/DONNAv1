#if DEBUG
import Foundation
import SwiftData

/// Example entries for looking at the app: launch with `-donna_demo YES`. Runs on an
/// in-memory database; notifications, widget and backups stay untouched.
@MainActor
enum DemoData {
    static func fill(_ context: ModelContext) {
        AppRouter.shared.tab = UserDefaults.standard.string(forKey: "donna_tab").flatMap(AppTab.init(rawValue:)) ?? .donna
        // `-donna_switch salbei`: changes the theme while running, to see that every surface follows in place.
        if let theme = UserDefaults.standard.string(forKey: "donna_switch").flatMap(DONNATheme.init(rawValue:)) {
            let before = UserDefaults.standard.object(forKey: DONNATheme.storageKey)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                ThemeStore.shared.select(theme)
                UserDefaults.standard.set(before, forKey: DONNATheme.storageKey)
            }
        }
        if UserDefaults.standard.bool(forKey: "donna_empty") { return }
        let h = CommandHandler(modelContext: context)
        let cal = Calendar.current
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: day, to: .now)!)!
        }
        _ = h.execute(.setSleepWindow(bedtime: at(0, 23, 30), wakeTime: at(0, 7, 30)))
        _ = h.execute(.createEvent(title: "Seminar CHI", start: at(0, 10, 15), end: at(0, 11, 45), locked: true, notes: "Raum 108"))
        _ = h.execute(.createEvent(title: "Mittag mit Jonas", start: at(0, 13), end: at(0, 14), locked: false, notes: nil, location: "Mensa, Von-Melle-Park 5, Hamburg"))
        _ = h.execute(.createEvent(title: "Zahnarzt", start: at(1, 9, 30), end: at(1, 10, 15), locked: false, notes: nil, prepMinutes: 30))
        _ = h.execute(.createEvent(title: "Geburtstag Oma", start: at(0, 0), end: at(0, 23, 59), locked: true, notes: nil, isAnnual: true))
        _ = h.execute(.createEvent(title: "Urlaub", start: cal.startOfDay(for: at(5, 0)), end: CalendarEvent.endOfDay(at(9, 0)), locked: false, notes: nil))
        _ = h.execute(.createEvent(title: "Party bei Lea", start: at(3, 21), end: at(4, 2), locked: false, notes: nil, allowsSleepHours: true))
        _ = h.execute(.createEventSeries(title: "Fußball", start: at(2, 18), end: at(2, 20), locked: false, notes: nil, recurrence: .weekly))
        _ = h.execute(.createTask(title: "Folien abgeben", dueDate: at(0, 18), priority: .high, dueTimeIncluded: true))
        _ = h.execute(.createTask(title: "Paket zur Post bringen", dueDate: cal.startOfDay(for: .now), priority: .none))
        _ = h.execute(.createTask(title: "Miete überweisen", dueDate: cal.startOfDay(for: at(3, 12)), priority: .medium))
        _ = h.execute(.createTask(title: "Fahrrad reparieren", dueDate: nil, priority: .none))
        let week = TaskWindow.nextWeek()
        _ = h.execute(.createTask(title: "Steuererklärung", dueDate: week.end, priority: .none, windowStart: week.start))
        if let bike = ((try? context.fetch(FetchDescriptor<DONNATask>())) ?? []).first(where: { $0.title == "Fahrrad reparieren" }) {
            _ = h.execute(.createTask(title: "Radtour planen", dueDate: nil, priority: .none, blockedBy: bike.id))
        }
        if UserDefaults.standard.bool(forKey: "donna_must") {
            let earlier = Date().addingTimeInterval(-10 * 60)
            for title in ["Kreatin", "Vitamin D3"] {
                _ = h.execute(.createRoutine(definition: RoutineDefinition(title: title, frequency: .daily, preferredTimeOfDay: earlier, durationMinutes: 5, category: .nutrition, kind: .must)))
                if let routine = ((try? context.fetch(FetchDescriptor<Routine>())) ?? []).first(where: { $0.title == title }) {
                    context.insert(RoutineOccurrence(routine: routine, scheduledDate: cal.date(bySetting: .second, value: 0, of: earlier) ?? earlier))
                }
            }
            _ = h.execute(.createRoutine(definition: RoutineDefinition(title: "Zähne putzen", frequency: .daily, preferredTimeOfDay: at(0, 7), durationMinutes: 5, category: .skincare, kind: .must, extraTimes: [22 * 60 + 30])))
            _ = h.execute(.createRoutine(definition: RoutineDefinition(title: "Pflanzen gießen", frequency: .custom, durationMinutes: 5, intervalDays: 7, startDate: at(0, 0), kind: .due)))
        }
        if UserDefaults.standard.bool(forKey: "donna_learn") {
            let start = Date().addingTimeInterval(-40 * 60)
            _ = h.execute(.createEvent(title: "Lernen Statistik", start: start, end: start.addingTimeInterval(4 * 3600), locked: false, notes: nil))
        }
        if UserDefaults.standard.bool(forKey: "donna_hint") {
            _ = h.execute(.postAssistantMessage(content: "„Mittag mit Jonas“ und „Schicht im Café“ überschneiden sich heute. Soll einer davon verschoben werden?", outputType: .proposal, isLocalOnly: true,
                actionsJSON: HintPayload(kind: .conflict, actions: [HintAction(label: "„Mittag mit Jonas“ auf 12:00", effect: .close), .reject("So lassen")], day: at(0, 13),
                                         entries: ((try? context.fetch(FetchDescriptor<CalendarEvent>())) ?? []).filter { $0.title == "Mittag mit Jonas" }.map(\.id)).json, tab: AppTab.calendar.rawValue))
        }
        for (title, category, frequency, hour, minutes, days) in [
            ("Sport", RoutineCategory.sport, RoutineFrequency.custom, 17, 45, [1, 2, 3, 4, 5, 6, 7]),
            ("Lesen", .learning, .daily, 21, 20, []), ("Gym", .sport, .custom, 8, 60, [2, 5]),
        ] {
            _ = h.execute(.createRoutine(definition: RoutineDefinition(
                title: title, frequency: frequency, preferredTimeOfDay: at(0, hour), durationMinutes: minutes, category: category, weekdays: days)))
        }
        _ = h.execute(.createRoutine(definition: RoutineDefinition(title: "Wasser trinken", frequency: .daily, durationMinutes: 5, category: .nutrition)))
        _ = h.execute(.createRoutine(definition: RoutineDefinition(title: "Yoga", frequency: .daily, durationMinutes: 45, category: .sport, isFlexible: true, dayPart: nil)))
        // A past week, so history and check-in have something to show.
        for routine in (try? context.fetch(FetchDescriptor<Routine>())) ?? [] where routine.title != "Gym" {
            for day in 1...6 {
                let when = routine.preferredTimeOfDay.map { at(-day, cal.component(.hour, from: $0)) } ?? cal.startOfDay(for: at(-day, 0))
                let done = routine.title == "Sport" ? day == 2 : day != 3
                context.insert(RoutineOccurrence(routine: routine, scheduledDate: when, status: done ? .completed : .skipped, completedAt: done ? when : nil))
            }
        }
        ExternalCalendars.shared.show([
            (id: "a", title: "Schicht im Café", start: at(0, 15), end: at(0, 17), isAllDay: false, calendar: "Arbeit", place: "Osterstraße 12"),
            (id: "b", title: "Statistik-Übung", start: at(1, 12), end: at(1, 13, 30), isAllDay: false, calendar: "Uni", place: nil),
            (id: "c", title: "Semesterferien", start: cal.startOfDay(for: at(2, 0)), end: cal.startOfDay(for: at(4, 0)), isAllDay: true, calendar: "Uni", place: nil),
        ])
        #if os(iOS)
        if UserDefaults.standard.bool(forKey: "donna_live"), UserDefaults.standard.bool(forKey: "donna_learn") {
            LearnControl.isSilent = false
            LearnBoard.shared.sync(modelContext: context)
        } else if UserDefaults.standard.bool(forKey: "donna_live") {
            let start = Date().addingTimeInterval(20 * 60)
            LiveActivities.sync(DayPlan(items: [.init(id: UUID(), title: "Seminar CHI", start: start, end: start.addingTimeInterval(5400), hasTime: true, kind: .event)]))
        }
        #endif
        if UserDefaults.standard.bool(forKey: "donna_finds") {
            for (index, kind) in [SkyFind.Kind.moon, .comet, .bigDipper, .nebula, .tent, .campfire, .balloon, .station, .fox, .starWhale, .orion, .pines, .lighthouse, .lavaPlanet, .observatory].enumerated() {
                let find = SkyFind(week: "2026-W\(10 + index)", kind: kind, seed: index * 37 + 5)
                _ = h.execute(.keepSkyFind(key: SkyReward.keyPrefix + find.week, value: String(decoding: (try? JSONEncoder().encode(find)) ?? Data(), as: UTF8.self)))
            }
        }
        // `-donna_skyweek before|after`: full light from last week; „after" has collected the find
        // two hours ago and checked off one routine since.
        if let mode = UserDefaults.standard.string(forKey: "donna_skyweek"),
           let lastWeek = SkyReward.iso.date(byAdding: .weekOfYear, value: -1, to: Date()) {
            _ = h.execute(.keepSkyFind(key: SkyReward.lightPrefix + SkyReward.week(lastWeek), value: "1.0000"))
            try? context.save()
            if mode == "after", let waiting = SkyReward.state(modelContext: context).waiting {
                _ = SkyReward.open(waiting, modelContext: context, now: Date().addingTimeInterval(-7200), roll: 0, pick: 0)
                let today = ((try? context.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
                    .filter { cal.isDateInToday($0.scheduledDate) && $0.status == .scheduled && $0.routine?.title == "Sport" }
                if let first = today.first { _ = h.execute(.completeOccurrence(id: first.id)) }
            }
        }
        try? context.save()
        DONNAUndoManager.shared.clear()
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
            case "event": EventEditorSheet()
            case "eventEdit": DemoPick<CalendarEvent> { EventEditorSheet(event: $0) } match: { $0.title == "Zahnarzt" }
            case "seriesEdit": DemoPick<CalendarEvent> { EventEditorSheet(event: $0) } match: { $0.seriesID != nil }
            case "multiEdit": DemoPick<CalendarEvent> { EventEditorSheet(event: $0) } match: { $0.isMultiDay }
            case "partyEdit": DemoPick<CalendarEvent> { EventEditorSheet(event: $0) } match: { $0.title.hasPrefix("Party") }
            case "taskEdit": DemoPick<DONNATask> { TaskEditorSheet(task: $0) } match: { $0.title == "Folien abgeben" }
            case "routineEdit": DemoPick<Routine> { RoutineEditorSheet(routine: $0) } match: { $0.title == "Gym" }
            case "routineDetail": NavigationStack { DemoPick<Routine> { RoutineDetailView(routine: $0) } match: { $0.title == "Sport" } }
            case "widget": DemoWidgets()
            case "sky": SkyScreen()
            case "finds": DemoFinds()
            case "place": SkyFindSheet(find: .init(week: "2026-W10", kind: .moon, seed: 5))
            case "find": WeekFindScreen(waiting: .init(week: "demo", stars: (0..<12).map { Date().addingTimeInterval(Double($0) * -50_123) })).frame(minWidth: 380, minHeight: 640)
            case "sports": SportTypesSheet()
            case "external":
                if let event = ExternalCalendars.shared.events.first { ExternalEventSheet(event: event) }
            case "profile": NavigationStack { LearnedProfileView() }
            case "storage": NavigationStack { StorageDashboardView() }
            default: OnboardingView()
            }
        }
    }
}
#endif

#if DEBUG
/// The first matching entry of the example data.
private struct DemoPick<Model: PersistentModel>: View {
    @Query private var items: [Model]
    let content: (Model) -> AnyView
    let match: (Model) -> Bool

    init(content: @escaping (Model) -> some View, match: @escaping (Model) -> Bool) {
        self.content = { AnyView(content($0)) }
        self.match = match
    }

    var body: some View {
        if let item = items.first(where: match) { content(item) }
    }
}
#endif

#if DEBUG && os(macOS)
import AppKit

/// `-donna_snapshot /path.png`: the demo draws its own window (and an open sheet) into a
/// file and quits. Works without screen access, also while the Mac is locked.
@MainActor
enum DemoSnapshot {
    static func runIfRequested() {
        guard TestEnvironment.isDemo, let path = UserDefaults.standard.string(forKey: "donna_snapshot") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            if let window = NSApp.windows.first(where: { $0.contentView != nil && $0.isVisible }) {
                save(window.attachedSheet ?? window, to: path)
            }
            NSApp.terminate(nil)
        }
    }

    private static func save(_ window: NSWindow, to path: String) {
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif

#if DEBUG
import SwiftUI

/// The widget in its three sizes, filled from the example data.
struct DemoWidgets: View {
    @Environment(\.modelContext) private var modelContext
    var body: some View {
        let plan = WidgetBridge.makePlan(modelContext: modelContext, now: .now)
        ScrollView {
            VStack(spacing: 16) {
                ForEach([(AgendaView.Size.small, 158.0, 158.0), (.medium, 338, 159), (.large, 338, 354)], id: \.2) { size, width, height in
                    AgendaView(plan: plan, date: .now, size: size).padding(16).frame(width: width, height: height)
                        .background(Color(skyHex: plan.backgroundHex), in: RoundedRectangle(cornerRadius: 24))
                }
            }
            .padding()
        }
        .background(Color.gray)
        .frame(minWidth: 380, minHeight: 720)
    }
}
#endif

#if DEBUG
/// Every find and a handful of stars side by side.
private struct DemoFinds: View {
    var body: some View {
        VStack {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 9)) {
                ForEach(Array(SkyFind.Kind.allCases.enumerated()), id: \.offset) { index, kind in
                    VStack { SkyFindView(find: .init(week: kind.rawValue, kind: kind, seed: index * 91 + 3)).frame(width: 104, height: 96); Text(kind.title).font(.caption2) }
                }
            }
            Canvas { context, _ in
                for i in 0..<24 {
                    SkyArt.star(context, at: CGPoint(x: 30 + (i % 12) * 62, y: 30 + (i / 12) * 60), radius: 6, seed: UInt64(i * 7717), brush: .init(accent: DS.Colors.warmAccent))
                }
            }
            .frame(height: 120)
        }
        .padding().background(Color(skyHex: "#0A0E1C")).frame(width: 1060, height: 980)
    }
}
#endif
