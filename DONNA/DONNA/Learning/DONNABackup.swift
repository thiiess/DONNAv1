import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Everything the user entered, as one JSON file. Used for the daily safety copy and to
/// carry data between Mac and iPhone (there is no iCloud sync without a paid account).
/// Not included: the chat, the Gemini key and the learned sleep averages.
struct DONNABackup: Codable {
    struct Sleep: Codable { let id: UUID; let date, bedtime, wakeTime: Date; let isProtected: Bool }

    var version = 1
    var createdAt = Date()
    var tasks: [TaskSnapshot] = []
    var events: [CalendarEventSnapshot] = []
    var routines: [RoutineSnapshot] = []
    var occurrences: [OccurrenceSnapshot] = []
    var sleep: [Sleep] = []
    var preferences: [PreferenceSnapshot] = []
    var modes: [ContextModeSnapshot] = []
    /// App settings (theme, notification times) as a property list.
    var settings = Data()

    static let settingKeys = [
        DONNATheme.storageKey, "donna_briefing_enabled", "donna_briefing_time", "donna_evening_enabled",
        "donna_evening_time", "donna_routine_followup_enabled", "donna_weekly_summary_enabled",
        "donna_weekly_summary_time", "donna_science_sport", "donna_science_sleep",
        "donna_science_learning", "donna_science_general", CustomSport.key,
    ]

    var isEmpty: Bool { tasks.isEmpty && events.isEmpty && routines.isEmpty }

    var summary: String {
        "\(events.count) Termine, \(tasks.count) Aufgaben, \(routines.count) Routinen"
    }

    @MainActor
    init(modelContext: ModelContext, defaults: UserDefaults = .standard) {
        func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? modelContext.fetch(FetchDescriptor<T>())) ?? [] }
        tasks = all(DONNATask.self).map { $0.snapshot() }
        events = all(CalendarEvent.self).map { $0.snapshot() }
        routines = all(Routine.self).map { $0.snapshot() }
        occurrences = all(RoutineOccurrence.self).filter { $0.routine != nil }.map { $0.snapshot() }
        sleep = all(SleepWindow.self).map {
            Sleep(id: $0.id, date: $0.date, bedtime: $0.bedtime, wakeTime: $0.wakeTime, isProtected: $0.isProtected)
        }
        preferences = all(Preference.self).map { $0.snapshot() }
        modes = all(ContextMode.self).map { $0.snapshot() }
        let values = Dictionary(uniqueKeysWithValues: Self.settingKeys.compactMap { key in
            defaults.object(forKey: key).map { (key, $0) }
        })
        settings = (try? PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)) ?? Data()
    }

    // MARK: File

    static func read(_ data: Data) throws -> DONNABackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601WithMilliseconds
        let backup = try decoder.decode(DONNABackup.self, from: data)
        guard backup.version == 1 else { throw CocoaError(.fileReadUnknown) }
        return backup
    }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601WithMilliseconds
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static func read(contentsOf url: URL) throws -> DONNABackup {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try read(Data(contentsOf: url))
    }

    func applySettings(to defaults: UserDefaults = .standard) {
        guard let values = try? PropertyListSerialization.propertyList(from: settings, format: nil) as? [String: Any] else { return }
        for key in Self.settingKeys { if let value = values[key] { defaults.set(value, forKey: key) } }
        ThemeStore.shared.reload()
    }
}

private extension JSONEncoder.DateEncodingStrategy {
    static let iso8601WithMilliseconds = custom { date, encoder in
        var container = encoder.singleValueContainer()
        try container.encode(date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted)))
    }
}

private extension JSONDecoder.DateDecodingStrategy {
    static let iso8601WithMilliseconds = custom { decoder in
        let text = try decoder.singleValueContainer().decode(String.self)
        return try Date(text, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted))
    }
}

// MARK: - Daily safety copy

@MainActor
enum BackupStore {
    static let keep = 14

    /// iPhone: visible in the Files app under „DONNA". Mac: next to the database.
    nonisolated static var folder: URL {
        #if os(iOS)
        URL.documentsDirectory.appending(path: "Sicherungen", directoryHint: .isDirectory)
        #else
        URL.applicationSupportDirectory.appending(path: "com.thieskleber.donna.DONNA/Sicherungen", directoryHint: .isDirectory)
        #endif
    }

    /// Newest first; the date in the name makes them sort.
    static func files(in folder: URL = folder) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("DONNA-") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// One copy per day. An empty database never replaces anything: the old copies are
    /// exactly what is needed then.
    @discardableResult
    static func saveDaily(modelContext: ModelContext, to folder: URL = folder, now: Date = Date()) -> URL? {
        save(modelContext: modelContext, name: "DONNA-\(DateFormatter.isoDate.string(from: now))", overwrite: false, to: folder)
    }

    @discardableResult
    static func save(modelContext: ModelContext, name: String, overwrite: Bool, to folder: URL = folder) -> URL? {
        let url = folder.appending(path: name + ".json")
        if !overwrite, FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { return nil }
        let backup = DONNABackup(modelContext: modelContext)
        guard !backup.isEmpty else { return nil }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try backup.data().write(to: url, options: .atomic)
            for old in files(in: folder).dropFirst(keep) { try? FileManager.default.removeItem(at: old) }
            return url
        } catch {
            #if DEBUG
            print("[DEBUG] BackupStore: \(error)")
            #endif
            return nil
        }
    }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    let content: Data
    init(content: Data) { self.content = content }
    init(configuration: ReadConfiguration) throws { content = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: content) }
}
