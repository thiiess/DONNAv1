import AppIntents
import SwiftData

/// Siri and the Shortcuts app (V2-S9). Everything is answered on the device.

struct TodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Was steht heute an?"
    static let description = IntentDescription("DONNA sagt dir, was heute geplant ist.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        ExternalCalendars.shared.refresh()
        return .result(dialog: "\(OverviewAnswers.answer(.today, modelContext: DONNAApp.container.mainContext))")
    }
}

struct RecoveryIntent: AppIntent {
    static let title: LocalizedStringResource = "Ich bin erschöpft"
    static let description = IntentDescription("Macht heute zu einem Erholungstag. Offene Routinen entfallen für heute.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await requestConfirmation(dialog: "Soll heute ein Erholungstag werden?")
        return .result(dialog: "\(Self.run(in: DONNAApp.container.mainContext))")
    }

    @MainActor
    static func run(in context: ModelContext) -> String {
        guard case .success = CommandHandler(modelContext: context).execute(.startRecoveryDay(date: Date())) else {
            return "Das hat gerade nicht geklappt."
        }
        return "Heute ist ein Erholungstag. Rückgängig machen kannst du das in DONNA."
    }
}

struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Aufgabe anlegen"
    static let description = IntentDescription("Legt eine Aufgabe ohne Datum an.")

    @Parameter(title: "Aufgabe", requestValueDialog: "Was soll auf die Liste?")
    var name: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(Self.run(name, in: DONNAApp.container.mainContext))")
    }

    @MainActor
    static func run(_ name: String, in context: ModelContext) -> String {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, case .success = CommandHandler(modelContext: context)
            .execute(.createTask(title: title, dueDate: nil, priority: .none)) else { return "Das hat gerade nicht geklappt." }
        return "„\(title)“ steht auf der Liste."
    }
}

/// The phrases are German; `de.lproj/AppShortcuts.strings` registers them for a German Siri.
struct DONNAShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TodayIntent(), phrases: ["Was hat \(.applicationName) heute geplant", "Was steht heute bei \(.applicationName) an"],
                    shortTitle: "Was steht heute an?", systemImageName: "calendar")
        AppShortcut(intent: RecoveryIntent(), phrases: ["Sag \(.applicationName) ich bin erschöpft", "Erholungstag mit \(.applicationName)"],
                    shortTitle: "Ich bin erschöpft", systemImageName: "moon.zzz")
        AppShortcut(intent: AddTaskIntent(), phrases: ["Neue Aufgabe in \(.applicationName)", "Aufgabe für \(.applicationName)"],
                    shortTitle: "Aufgabe anlegen", systemImageName: "checkmark.circle")
    }
}
