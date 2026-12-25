//
//  DONNAApp.swift
//  DONNA
//
//  Created by Thies Kleber on 19.05.26.
//

import SwiftUI
import SwiftData
#if os(iOS)
import BackgroundTasks
#endif

@main
struct DONNAApp: App {
    @AppStorage("donna_onboarding_completed") private var onboardingCompleted = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var lastRefresh = Date.distantPast

    /// Shared with Siri and Shortcuts, which run without a window.
    static let container: ModelContainer = {
        let schema = Schema([
            DONNATask.self,
            CalendarEvent.self,
            Routine.self,
            RoutineOccurrence.self,
            SleepWindow.self,
            Preference.self,
            LearnedProfile.self,
            ChatMessage.self,
            ContextMode.self,
        ])

        do {
            return try ModelContainer(for: schema, configurations: [DONNAStore.configuration(schema: schema)])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()
    private var sharedModelContainer: ModelContainer { Self.container }

    init() {
        // Dates and 24-hour times in German, also where the system region is another one:
        // the pickers on the Mac ignore the environment's locale.
        UserDefaults.standard.set("de_DE", forKey: "AppleLocale")
        // R1-17: the morning card is on for new users; whoever set DONNA up before keeps their state.
        if !TestEnvironment.isIsolated { BriefingDefault.settle() }
        NotificationActionHandler.shared.install(container: sharedModelContainer)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(DS.Colors.warmAccent)
                .overlay { NightDimming() }
                .preferredColorScheme(.dark)
                // The interface is German, so dates and 24-hour times are too.
                .environment(\.locale, Locale(identifier: "de_DE"))
                #if os(macOS)
                // Bound the root view so AppKit's window-sizes-to-content behavior
                // cannot grow the window with chat content (maxHeight .infinity lets
                // the window fill fullscreen while the scroll view clips inside).
                .frame(
                    minWidth: 800, idealWidth: 1000, maxWidth: .infinity,
                    minHeight: 560, idealHeight: 720, maxHeight: .infinity
                )
                #endif
                .sheet(isPresented: Binding(
                    get: { !onboardingCompleted },
                    set: { _ in }
                )) {
                    OnboardingView()
                        .modelContainer(sharedModelContainer)
                }
                .onChange(of: ThemeStore.shared.theme) { _, _ in
                    WidgetBridge.refresh(modelContext: sharedModelContainer.mainContext)
                }
                // Tapping a widget: donna://calendar
                .onOpenURL { url in
                    if let tab = url.host().flatMap(AppTab.init(rawValue:)) { AppRouter.shared.tab = tab }
                }
                .onAppear {
                    #if DEBUG
                    if TestEnvironment.isDemo {
                        DemoData.fill(sharedModelContainer.mainContext)
                        #if os(macOS)
                        DemoSnapshot.runIfRequested()
                        #endif
                        return
                    }
                    #endif
                    guard !TestEnvironment.isRunningTests else { return }
                    deleteTestMessagesOnce()
                    // Not on top of the first questions.
                    if onboardingCompleted { NotificationScheduler.shared.requestPermissionIfNeeded() }
                    runProactiveMonitor()
                }
                .onChange(of: onboardingCompleted) { _, done in
                    if done, !TestEnvironment.isIsolated { NotificationScheduler.shared.requestPermissionIfNeeded() }
                }
                // The app stays in memory for days: without this, briefing, routines and
                // reminders would only be brought up to date after a restart.
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active, !TestEnvironment.isIsolated else { return }
                    ExternalCalendars.shared.refresh()
                    WidgetBridge.refresh(modelContext: sharedModelContainer.mainContext)
                    guard Date().timeIntervalSince(lastRefresh) > 10 * 60 else { return }
                    runProactiveMonitor()
                }
        }
        .modelContainer(sharedModelContainer)
        #if os(macOS)
        .defaultSize(width: 1000, height: 720)
        .commands {
            // Keeps undo reachable after the toast has faded — until the next action.
            CommandGroup(after: .undoRedo) {
                Button(DONNAUndoManager.shared.actionLabel.map { "Rückgängig: \($0)" } ?? "Letzte DONNA-Aktion rückgängig") {
                    _ = CommandHandler(modelContext: sharedModelContainer.mainContext).execute(.undo)
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!DONNAUndoManager.shared.canUndo)
            }
        }
        #endif
        #if os(iOS)
        .backgroundTask(.appRefresh(ProactiveMonitor.bgRefreshIdentifier)) {
            await MainActor.run {
                ExternalCalendars.shared.refresh()
                let context = sharedModelContainer.mainContext
                BackupStore.saveDaily(modelContext: context)
                _ = CommandHandler(modelContext: context).execute(.extendRoutineOccurrences)
                let monitor = ProactiveMonitor()
                monitor.run(modelContext: context)
                monitor.generateMorningBriefingIfDue(modelContext: context)
                monitor.generateWeeklySummaryIfDue(modelContext: context)
                NotificationScheduler.shared.rescheduleAll(modelContext: context)
                WidgetBridge.refresh(modelContext: context)
                ProactiveMonitor.scheduleNextBackgroundRefresh()
                NotificationScheduler.shared.updateBadgeCount(modelContext: context)
            }
        }
        #endif
    }

    @MainActor
    private func runProactiveMonitor() {
        lastRefresh = Date()
        // Opening the app: after five silent days the first start is a return (run 3).
        ReturnFlow.noteOpening(now: Date())
        BriefingTime.adoptWakeTimeOnce(modelContext: sharedModelContainer.mainContext)
        ExternalCalendars.shared.refresh()
        let context = sharedModelContainer.mainContext
        // First of all, before anything touches the data.
        BackupStore.saveDaily(modelContext: context)
        _ = CommandHandler(modelContext: context).execute(.purgeOrphanedOccurrences)
        _ = CommandHandler(modelContext: context).execute(.extendEventSeries)
        _ = CommandHandler(modelContext: context).execute(.extendRoutineOccurrences)
        NotificationScheduler.shared.rescheduleAll(modelContext: context)
        WidgetBridge.refresh(modelContext: context)
        let monitor = ProactiveMonitor()
        monitor.generateMorningBriefingIfDue(modelContext: context)
        monitor.generateWeeklySummaryIfDue(modelContext: context)
        // Hints wait for a quiet moment (V2-S7): three seconds in, and never into a conversation.
        Swift.Task { @MainActor in
            try? await Swift.Task.sleep(for: .seconds(3))
            for _ in 0..<20 where ChatSession.shared.isSending || ChatSession.shared.orchestrator?.phase == .awaitingConsent {
                try? await Swift.Task.sleep(for: .seconds(15))
            }
            guard !ChatSession.shared.isSending, ChatSession.shared.orchestrator?.phase != .awaitingConsent else { return }
            withAnimation(DS.animation) { monitor.run(modelContext: context) }
            NotificationScheduler.shared.updateBadgeCount(modelContext: context)
        }
        NotificationScheduler.shared.updateBadgeCount(modelContext: context)
        DataLifecycleManager.shared.runIfNeeded(modelContext: context)
        #if os(iOS)
        ProactiveMonitor.scheduleNextBackgroundRefresh()
        #endif
    }

    @MainActor
    private func deleteTestMessagesOnce() {
        guard !UserDefaults.standard.bool(forKey: "didCleanTestMessages3") else { return }
        _ = CommandHandler(modelContext: sharedModelContainer.mainContext)
            .execute(.clearChatHistory)
        UserDefaults.standard.set(true, forKey: "didCleanTestMessages3")
    }
}
