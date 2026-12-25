import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Sleep hours: set once in onboarding before, now changeable at any time.
struct SleepSettingsSection: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SleepWindow.date, order: .reverse) private var windows: [SleepWindow]
    @State private var isEditing = false

    private var current: SleepWindow? { windows.first }

    private var label: some View {
        HStack(spacing: 8) {
            Image(systemName: "moon.zzz")
            Text("Schlafzeit").lineLimit(1).minimumScaleFactor(0.6)
        }
        .foregroundStyle(DS.Colors.textPrimary)
    }

    @ViewBuilder
    private var value: some View {
        if let current, current.isProtected {
            Text("\(current.bedtime, format: .dateTime.hour().minute()) – \(current.wakeTime, format: .dateTime.hour().minute())")
                .foregroundStyle(DS.Colors.textSecondary)
        } else {
            Text("Nicht eingetragen").foregroundStyle(DS.Colors.textTertiary)
        }
    }

    var body: some View {
        Section {
            Button { isEditing = true } label: {
                // Largest text (R2-15): the value goes below the label, „Schlafzeit" never breaks mid-word.
                ViewThatFits(in: .horizontal) {
                    HStack {
                        label
                        Spacer()
                        value
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        label
                        value
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } header: {
            DonnaSectionHeader("Schlaf")
        } footer: {
            Text("In dieser Zeit legt DONNA keine Termine an.").foregroundStyle(DS.Colors.textTertiary)
        }
        .listRowBackground(DS.Colors.backgroundSecondary)
        .sheet(isPresented: $isEditing) { SleepEditorSheet(window: current) }
    }
}

private struct SleepEditorSheet: View {
    @Environment(\.modelContext) private var modelContext
    @State private var isProtected: Bool
    @State private var bedtime: Date
    @State private var wakeTime: Date

    init(window: SleepWindow?) {
        let cal = Calendar.current
        _isProtected = State(initialValue: window?.isProtected ?? true)
        _bedtime = State(initialValue: window?.bedtime ?? cal.date(bySettingHour: 23, minute: 0, second: 0, of: .now) ?? .now)
        _wakeTime = State(initialValue: window?.wakeTime ?? cal.date(bySettingHour: 7, minute: 0, second: 0, of: .now) ?? .now)
    }

    var body: some View {
        EditorSheet(title: "Schlafzeit", canSave: true, onSave: {
            _ = CommandHandler(modelContext: modelContext)
                .execute(.setSleepWindow(bedtime: bedtime, wakeTime: wakeTime, isProtected: isProtected))
        }) {
            Toggle("Schlafzeit schützen", isOn: $isProtected.animation())
            if isProtected {
                DatePicker("Schlafen ab", selection: $bedtime, displayedComponents: .hourAndMinute)
                DatePicker("Aufstehen um", selection: $wakeTime, displayedComponents: .hourAndMinute)
            }
        }
    }
}

/// Are notifications allowed at all — and a button to see one arrive.
struct NotificationStatusRow: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var isAllowed: Bool?
    @State private var testSent = false

    var body: some View {
        Group {
            if isAllowed == false {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Mitteilungen sind für DONNA ausgeschaltet. Ohne sie kommen keine Erinnerungen.")
                        .font(.callout)
                        .foregroundStyle(DS.Colors.textSecondary)
                    Button("In den Systemeinstellungen erlauben") { openURL(Self.settingsURL) }
                        .buttonStyle(.donna)
                }
            } else {
                Button {
                    Swift.Task { @MainActor in
                        isAllowed = await NotificationScheduler.shared.requestPermission()
                        guard isAllowed == true else { return }
                        NotificationScheduler.shared.sendTest()
                        testSent = true
                        try? await Swift.Task.sleep(for: .seconds(6))
                        testSent = false
                    }
                } label: {
                    SettingsAction(testSent ? "Kommt in 5 Sekunden" : "Testmitteilung senden", icon: "bell")
                }
                .buttonStyle(.plain)
                .disabled(testSent)
            }
        }
        .task(id: scenePhase) { isAllowed = await NotificationScheduler.shared.isAuthorized() }
    }

    private static var settingsURL: URL {
        #if os(iOS)
        URL(string: UIApplication.openNotificationSettingsURLString)!
        #else
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!
        #endif
    }
}

/// A tappable row in the settings: same size and icon as its neighbours, in the accent.
struct SettingsAction: View {
    let title: String
    let icon: String
    let color: Color
    init(_ title: String, icon: String, color: Color = DS.Colors.warmAccent) {
        self.title = title
        self.icon = icon
        self.color = color
    }

    var body: some View {
        Label(title, systemImage: icon)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// The „Daten" group: rows given by the settings, then export, import and the daily safety copies.
struct BackupSettingsSection<Extra: View>: View {
    private struct Pending: Identifiable { let id = UUID(); let backup: DONNABackup }

    @Environment(\.modelContext) private var modelContext
    @State private var exportDocument: BackupDocument?
    @State private var isImporting = false
    @State private var pending: Pending?
    @State private var message: String?
    @State private var copies: [URL] = []
    private let extra: Extra

    init(@ViewBuilder extra: () -> Extra) { self.extra = extra() }

    var body: some View {
        Section {
            extra
            Button {
                do { exportDocument = BackupDocument(content: try DONNABackup(modelContext: modelContext).data()) }
                catch { message = "Der Export hat nicht geklappt." }
            } label: { SettingsAction("Daten exportieren", icon: "square.and.arrow.up") }
            .buttonStyle(.plain)
            Button { isImporting = true } label: { SettingsAction("Daten importieren", icon: "square.and.arrow.down") }
                .buttonStyle(.plain)
            if !copies.isEmpty {
                Menu {
                    ForEach(copies, id: \.self) { url in
                        Button(url.deletingPathExtension().lastPathComponent) { load(url) }
                    }
                } label: { SettingsAction("Sicherung wiederherstellen", icon: "clock.arrow.circlepath") }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
            }
        } header: {
            DonnaSectionHeader("Daten")
        } footer: {
            Text(footer).foregroundStyle(DS.Colors.textTertiary)
        }
        .listRowBackground(DS.Colors.backgroundSecondary)
        .onAppear { copies = BackupStore.files() }
        .fileExporter(isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
                      document: exportDocument, contentType: .json,
                      defaultFilename: "DONNA-Export-\(DateFormatter.isoDate.string(from: .now))") { result in
            if case .failure = result { message = "Der Export hat nicht geklappt." }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { load(url) }
        }
        .sheet(item: $pending) { item in
            ImportSheet(backup: item.backup) { replace in run(item.backup, replace: replace) }
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        }
    }

    private var footer: String {
        let last = copies.first.map { "Letzte Sicherung: \($0.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "DONNA-", with: "")). " } ?? ""
        return last + "DONNA sichert einmal am Tag automatisch auf diesem Gerät. Mit Export und Import überträgst du deine Daten zwischen Mac und iPhone. Chat und API-Schlüssel sind nicht enthalten."
    }

    private func load(_ url: URL) {
        do { pending = Pending(backup: try DONNABackup.read(contentsOf: url)) }
        catch { message = "Das ist keine lesbare DONNA-Sicherung." }
    }

    private func run(_ backup: DONNABackup, replace: Bool) {
        // Whatever is here now can be brought back with the safety copy.
        BackupStore.save(modelContext: modelContext, name: "DONNA-\(DateFormatter.isoDate.string(from: .now))-vor-Import", overwrite: true)
        switch CommandHandler(modelContext: modelContext).execute(.importBackup(backup, replace: replace)) {
        case .success:
            if replace { backup.applySettings() }
            message = "Übernommen: \(backup.summary)."
        default:
            message = "Der Import hat nicht geklappt. Es wurde nichts geändert."
        }
        copies = BackupStore.files()
    }
}

private struct ImportSheet: View {
    let backup: DONNABackup
    let onImport: (Bool) -> Void
    @State private var replace = false

    var body: some View {
        EditorSheet(title: "Daten importieren", saveLabel: "Importieren", canSave: true, onSave: { onImport(replace) }) {
            VStack(alignment: .leading, spacing: 6) {
                Text(backup.summary).font(DS.Typography.subheading)
                Text("Stand: \(backup.createdAt, format: .dateTime.day().month(.wide).hour().minute())")
                    .foregroundStyle(DS.Colors.textSecondary)
            }
            HStack(spacing: 8) {
                ChoiceChip(label: "Hinzufügen", isOn: !replace) { replace = false }
                ChoiceChip(label: "Alles ersetzen", isOn: replace) { replace = true }
            }
            Text(replace
                 ? "Danach ist hier genau das, was in der Datei steht. Einträge, die es nur auf diesem Gerät gibt, sind weg."
                 : "Einträge aus der Datei kommen dazu oder aktualisieren vorhandene. Nichts wird gelöscht.")
                .font(.callout)
                .foregroundStyle(DS.Colors.textSecondary)
            Text("Vorher wird automatisch eine Sicherung angelegt.")
                .font(.caption)
                .foregroundStyle(DS.Colors.textTertiary)
        }
    }
}
