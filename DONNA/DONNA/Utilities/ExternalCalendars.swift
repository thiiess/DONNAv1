import CryptoKit
import EventKit
import Foundation
import Observation

/// Reads the calendars of this device (Apple, Google, Exchange …) and never writes to them
/// (V2-S6b). Nothing is stored in DONNA's database and nothing goes to Gemini.
@MainActor
@Observable
final class ExternalCalendars {
    static let shared = ExternalCalendars()

    struct Source: Identifiable, Equatable {
        let id: String
        let title: String
        let account: String
    }

    static let enabledKey = "donna_external_calendars"
    private static let hiddenKey = "donna_external_calendars_hidden"

    /// Plain CalendarEvent values outside the database: every view and rule that can read an
    /// event can read these, but a command would not find them. `isExternal` tells them apart.
    private(set) var events: [CalendarEvent] = []
    private(set) var sources: [Source] = []
    private(set) var calendarNames: [UUID: String] = [:]
    private(set) var isDenied = false

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?
    private var hidden: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: Self.hiddenKey) }
    }

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) && !TestEnvironment.isIsolated }

    func isShown(_ source: Source) -> Bool { !hidden.contains(source.id) }
    func setShown(_ source: Source, _ shown: Bool) {
        if shown { hidden.remove(source.id) } else { hidden.insert(source.id) }
        refresh()
    }

    /// Asks for access the first time. Returns whether reading is possible.
    func enable() async -> Bool {
        guard !TestEnvironment.isIsolated else { return false }
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        isDenied = !granted
        UserDefaults.standard.set(granted, forKey: Self.enabledKey)
        refresh()
        return granted
    }

    func disable() {
        UserDefaults.standard.set(false, forKey: Self.enabledKey)
        events = []
        sources = []
        calendarNames = [:]
    }

    /// On start, when the app becomes active and when the system reports a change.
    func refresh(now: Date = Date()) {
        guard isEnabled else { return }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            isDenied = true
            events = []
            return
        }
        isDenied = false
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
                MainActor.assumeIsolated { ExternalCalendars.shared.refresh() }
            }
        }
        let calendars = store.calendars(for: .event)
        sources = calendars.map { Source(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        let shown = calendars.filter { !hidden.contains($0.calendarIdentifier) }
        // An empty list would mean „all calendars" to EventKit.
        guard !shown.isEmpty else { events = []; return }

        let cal = Calendar.current
        let from = cal.date(byAdding: .month, value: -2, to: now) ?? now
        let to = cal.date(byAdding: .month, value: 12, to: now) ?? now
        let found = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: shown))
        show(found.filter { $0.status != .canceled }.map {
            (id: $0.calendarItemIdentifier, title: $0.title ?? "Termin", start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay, calendar: $0.calendar.title, place: $0.location)
        })
    }

    /// True if a text names one of these events: it must stay out of the history sent to Gemini.
    func isQuoted(in text: String) -> Bool { events.contains { text.contains("„\($0.title)“") } }

    /// The same entry gets the same id on every refresh, so a hint about it comes only once.
    private static func stableID(_ entry: Entry) -> UUID {
        let digest = Array(SHA256.hash(data: Data("\(entry.id)|\(entry.start.timeIntervalSince1970)".utf8)))
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7],
                           digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }

    typealias Entry = (id: String, title: String, start: Date, end: Date, isAllDay: Bool, calendar: String, place: String?)

    func show(_ entries: [Entry]) {
        var names: [UUID: String] = [:]
        // Drop doubles: the same entry can be in two accounts.
        var seen = Set<UUID>()
        events = entries.filter { seen.insert(Self.stableID($0)).inserted }.map { entry in
            let cal = Calendar.current
            var start = entry.start, end = entry.end
            if entry.isAllDay {
                // Whole days are 00:00–23:59 in DONNA; other calendars end at the next midnight or at 23:59:59.
                start = cal.startOfDay(for: start)
                end = CalendarEvent.endOfDay(max(start, end.addingTimeInterval(-1)))
            }
            let event = CalendarEvent(id: Self.stableID(entry), title: entry.title, startTime: start, endTime: max(end, start.addingTimeInterval(60)))
            event.location = entry.place
            names[event.id] = entry.calendar
            return event
        }
        calendarNames = names
    }
}

extension CalendarEvent {
    /// From another calendar: shown and considered, never changed.
    @MainActor var isExternal: Bool { ExternalCalendars.shared.calendarNames[id] != nil }
}
