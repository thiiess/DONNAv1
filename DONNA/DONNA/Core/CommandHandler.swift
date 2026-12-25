import Foundation
import SwiftData

// MARK: - Change Descriptors

/// Describes a single field update: unchanged, set to a value, or cleared (nil).
enum FieldChange<T> {
    case unchanged
    case set(T)
    case clear // only valid for optional fields
}

struct TaskChanges {
    var title: FieldChange<String> = .unchanged
    var notes: FieldChange<String> = .unchanged
    var status: FieldChange<TaskStatus> = .unchanged
    var dueDate: FieldChange<Date> = .unchanged
    var dueTimeIncluded: FieldChange<Bool> = .unchanged
    var priority: FieldChange<Priority> = .unchanged
    var blockedBy: FieldChange<UUID> = .unchanged
    var windowStart: FieldChange<Date> = .unchanged
}

struct EventChanges {
    var title: FieldChange<String> = .unchanged
    var startTime: FieldChange<Date> = .unchanged
    var endTime: FieldChange<Date> = .unchanged
    var isLocked: FieldChange<Bool> = .unchanged
    /// The user was told that the time is in the sleep hours and wants it anyway.
    var allowsSleepHours = false
    var isAnnual: FieldChange<Bool> = .unchanged
    var notes: FieldChange<String> = .unchanged
    var prepTimeMinutes: FieldChange<Int> = .unchanged
    var location: FieldChange<String> = .unchanged
}

struct RoutineDefinition {
    var title: String
    var frequency: RoutineFrequency
    var preferredTimeOfDay: Date?
    var durationMinutes: Int
    var priority: Priority
    var category: RoutineCategory
    var colorHex: String
    var maxSkipsBeforeWarning: Int
    /// Calendar weekdays (1 = Sunday), only for `.custom`.
    var weekdays: [Int]
    var isFlexible = false
    var dayPart: DayPart?
    /// Every n-th day instead of weekdays (n >= 2).
    var intervalDays = 0
    var startDate: Date?
    var kind: RoutineKind
    /// Further times on the same day, in minutes since midnight.
    var extraTimes: [Int]

    init(
        title: String,
        frequency: RoutineFrequency,
        preferredTimeOfDay: Date? = nil,
        durationMinutes: Int,
        priority: Priority = .none,
        category: RoutineCategory = .custom,
        colorHex: String = "#FFFFFF",
        maxSkipsBeforeWarning: Int = 2,
        weekdays: [Int] = [],
        isFlexible: Bool = false,
        dayPart: DayPart? = nil,
        intervalDays: Int = 0,
        startDate: Date? = nil,
        kind: RoutineKind = .build,
        extraTimes: [Int] = []
    ) {
        self.title = title
        self.frequency = frequency
        self.preferredTimeOfDay = preferredTimeOfDay
        self.durationMinutes = durationMinutes
        self.priority = priority
        self.category = category
        self.colorHex = colorHex
        self.maxSkipsBeforeWarning = maxSkipsBeforeWarning
        self.weekdays = weekdays
        self.isFlexible = isFlexible
        self.dayPart = dayPart
        self.intervalDays = intervalDays
        self.startDate = startDate
        self.kind = kind
        self.extraTimes = extraTimes
    }
}

// MARK: - Command Enum

enum DONNACommand {
    // Tasks
    /// `dueTimeIncluded` = `dueDate` carries a real time of day, so there is a reminder for it.
    case createTask(title: String, dueDate: Date?, priority: Priority, notes: String? = nil, dueTimeIncluded: Bool = false, blockedBy: UUID? = nil, windowStart: Date? = nil)
    case updateTask(id: UUID, changes: TaskChanges)
    case completeTask(id: UUID)
    case reopenTask(id: UUID)
    case deleteTask(id: UUID)

    // Calendar
    case createEvent(title: String, start: Date, end: Date, locked: Bool, notes: String?, isAnnual: Bool = false, prepMinutes: Int? = nil, allowsSleepHours: Bool = false, category: RoutineCategory? = nil, location: String? = nil)
    case updateEvent(id: UUID, changes: EventChanges)
    case deleteEvent(id: UUID)
    /// Creates a recurring series: one CalendarEvent per occurrence, `eventSeriesHorizonWeeks` ahead.
    case createEventSeries(title: String, start: Date, end: Date, locked: Bool, notes: String?, recurrence: EventRecurrence, allowsSleepHours: Bool = false, location: String? = nil)
    /// Saves `changes` and turns the single event into the first one of a series.
    case repeatEvent(id: UUID, changes: EventChanges, recurrence: EventRecurrence)
    /// Deletes the series instances starting on or after `from` and ends the series there.
    case deleteEventSeries(seriesID: UUID, from: Date)
    /// Applies the new values of the instance `id` to it and every later one of its series.
    case updateEventSeries(from: UUID, changes: EventChanges)
    /// Housekeeping on app start: tops running series up to the horizon. Not undoable.
    case extendEventSeries
    /// Housekeeping on app start: keeps every active routine scheduled 30 days ahead
    /// (occurrences used to be generated only once, at creation). Not undoable.
    case extendRoutineOccurrences

    // Routines
    case createRoutine(definition: RoutineDefinition)
    case updateRoutine(id: UUID, title: String, frequency: RoutineFrequency, preferredTimeOfDay: Date?, durationMinutes: Int? = nil, category: RoutineCategory? = nil, weekdays: [Int]? = nil, isFlexible: Bool? = nil, dayPart: DayPart? = nil, intervalDays: Int? = nil, startDate: Date? = nil, kind: RoutineKind? = nil, extraTimes: [Int]? = nil)
    /// Pausing keeps the history and drops the planned days; resuming plans them again.
    case setRoutineActive(id: UUID, active: Bool)
    case deleteRoutine(id: UUID)
    /// `minutes`: how long it really was; every started routine counts.
    case completeOccurrence(id: UUID, minutes: Int? = nil)
    /// Everything that was due at the same time, with one tap.
    case completeOccurrences(ids: [UUID])
    /// A small version, for today only.
    case shrinkOccurrence(id: UUID, minutes: Int)
    /// Back to open after a completion or skip by mistake.
    case reopenOccurrence(id: UUID)
    case skipOccurrence(id: UUID, reason: String?)
    case rescheduleOccurrence(id: UUID, newDate: Date, place: FieldChange<String> = .unchanged)
    /// Deletes occurrences whose routine no longer exists (leftovers from before the
    /// `.cascade` delete rule). Housekeeping, run on app start.
    case purgeOrphanedOccurrences

    // Recovery (V2-S3 Erschöpfungs-Modus)
    /// Marks `date` as a recovery day: records `exhaustion_day_<date>` and makes the day's
    /// still-open, non-high-priority routine occurrences optional (skipped, can still be done).
    case startRecoveryDay(date: Date)

    // Sleep
    /// Every night from now on. `isProtected: false` switches the protection off.
    case setSleepWindow(bedtime: Date, wakeTime: Date, isProtected: Bool = true)

    // Preferences & Profile
    case confirmPreference(key: String, value: String)
    case setExplicitPreference(key: String, value: String)
    /// A find or the light of a week. Not undoable: taking a find back would only mean drawing again.
    case keepSkyFind(key: String, value: String)
    case deleteLearnedItem(key: String)
    /// Stores what the user agreed to let DONNA remember after a check-in. Not undoable, so
    /// it cannot replace the undo of the routine change right before; deletable in Settings.
    case rememberNotes([MemoryNote])

    // Context
    case activateContextMode(name: String, until: Date?)
    case deactivateContextMode

    // Chat
    /// Inserts a user-authored ChatMessage from the input field.
    /// `isLocalOnly` keeps a message out of the history sent to Gemini.
    case postUserMessage(content: String, isLocalOnly: Bool = false)
    /// Inserts an assistant-authored ChatMessage (e.g. the morning briefing).
    /// Routed through CommandHandler so all persistent writes stay in one place.
    case postAssistantMessage(content: String, outputType: AIOutputType, isBriefing: Bool = false, isLocalOnly: Bool = false, actionsJSON: String? = nil, tab: String? = nil)
    /// Removes the buttons below one of DONNA's messages after one was tapped.
    case resolveHint(id: UUID)
    /// Deletes a chat message and everything after it (edit and regenerate).
    case deleteMessages(from: UUID)
    /// Several new entries confirmed on one card („zahnarzt mi 8.30 elternabend do 19uhr"):
    /// all or nothing, undone together.
    case batch([DONNACommand])
    /// Several single events at once (learning time before an exam); undone together.
    case createEvents(title: String, slots: [(start: Date, end: Date)])
    /// „Gym" is today's „Sport": the entry takes title, time and length, the separate event goes.
    case countAsRoutine(occurrenceID: UUID, eventID: UUID?, title: String, start: Date, minutes: Int)
    /// „Morgen Sport von 17 bis 19 Uhr, Fußball": one day only, also outside the rhythm.
    case planRoutineOnce(routineID: UUID, title: String, start: Date, minutes: Int)
    /// Brings back what a recovery day dropped, one day later.
    case moveToTomorrow(ids: [UUID])
    /// Skips several missed days of a routine at once.
    case skipOccurrences(ids: [UUID])
    /// Marks every unread assistant ChatMessage as read (used when the chat view appears).
    case markAssistantMessagesRead
    /// Deletes every ChatMessage (Settings → „Chat-Verlauf löschen" and the one-shot
    /// test-message purge in DONNAApp both route through this).
    case clearChatHistory
    /// Collapses/dismisses a pinned briefing card without deleting the message.
    case dismissBriefing(id: UUID)

    // Backup
    /// Not undoable: a safety copy is written first (see BackupStore).
    case importBackup(DONNABackup, replace: Bool)

    // Undo
    case undo
}

// MARK: - Result Types

enum CommandError: Error, LocalizedError {
    case conflictDetected(description: String)
    case sleepWindowViolation
    case validationFailed(reason: String)
    case notFound(id: UUID)
    case undoUnavailable

    var errorDescription: String? {
        switch self {
        case .conflictDetected(let desc):   return desc
        case .sleepWindowViolation:         return "Diese Zeit liegt im Schlafschutzfenster."
        case .validationFailed(let reason): return reason
        case .notFound(let id):             return "Objekt nicht gefunden: \(id)"
        case .undoUnavailable:              return "Kein Undo verfügbar."
        }
    }
}

enum CommandResult {
    /// The mutation happened. `warning` carries a soft, non-blocking advisory the caller may
    /// surface (e.g. an event overlap); `case .success` without a binding still matches.
    case success(warning: String? = nil)
    case blocked(reason: String)
    case failure(CommandError)
}

// MARK: - CommandHandler

@MainActor
final class CommandHandler {
    private let modelContext: ModelContext
    /// Shared across all CommandHandler instances: views and services create a fresh
    /// handler per call, so a per-instance manager would lose the undo stack immediately.
    let undoManager: DONNAUndoManager
    private let conflictDetector: ConflictDetector
    private let routineScheduler: RoutineScheduler
    /// Set by create handlers so execute() can register a "delete it again" undo.
    private var createdObject: (UndoableModel, UUID)?
    /// Set by handleCreateEventSeries — undo deletes the whole new series.
    private var createdSeries: UUID?
    private var createdEvents: [UUID] = []

    /// How far ahead recurring series are materialised.
    static let eventSeriesHorizonWeeks = 12

    /// The current time; tests and the chat pass their own clock.
    private let now: () -> Date

    init(modelContext: ModelContext, now: @escaping () -> Date = Date.init) {
        self.modelContext = modelContext
        self.now = now
        self.undoManager = DONNAUndoManager.shared
        self.conflictDetector = ConflictDetector()
        self.routineScheduler = RoutineScheduler()
    }

    func execute(_ command: DONNACommand) -> CommandResult {
        if case .undo = command { return handleUndo() }
        if case .batch(let commands) = command { return executeBatch(commands, label: undoLabel(for: command) ?? "Einträge erstellt") }

        // Undo: capture the pre-execution state, run, and register the snapshot only if
        // the command actually changed something. Chat and housekeeping commands are not
        // undoable and leave the pending undo untouched — otherwise the "Erledigt." message
        // posted right after a confirmed proposal would wipe that proposal's undo.
        let label = undoLabel(for: command)
        let before = label == nil ? nil : captureSnapshot(for: command)
        createdObject = nil
        createdSeries = nil
        createdEvents = []

        let result = dispatch(command)

        if case .success = result, label != nil {
            // Reminders always mirror the data (V2 Spec-Analyse: none were ever scheduled).
            NotificationScheduler.shared.rescheduleAll(modelContext: modelContext)
            WidgetBridge.refresh(modelContext: modelContext)
        }

        if case .success = result, let label, let snapshot = undoSnapshot(before: before) {
            undoManager.register(snapshot, label: label)
        }
        return result
    }

    /// What undoes the command that just ran: set by its handler or captured before it.
    private func undoSnapshot(before: DONNASnapshot?) -> DONNASnapshot? {
        if let seriesID = createdSeries {
            // Restoring the original first takes it out of the series again.
            return before.map { .multiple([$0, .createdSeries(seriesID)]) } ?? .createdSeries(seriesID)
        }
        if !createdEvents.isEmpty { return .multiple(createdEvents.map { .created(.calendarEvent, id: $0) }) }
        if let (kind, id) = createdObject { return .created(kind, id: id) }
        return before
    }

    /// One card, several entries: every one or none, and one undo for all of them.
    private func executeBatch(_ commands: [DONNACommand], label: String) -> CommandResult {
        guard !commands.isEmpty else { return .failure(.validationFailed(reason: "Keine Einträge.")) }
        var done: [DONNASnapshot] = []
        for command in commands {
            // Only data commands belong on such a card.
            guard undoLabel(for: command) != nil, !{ if case .batch = command { true } else { false } }() else {
                return .failure(.validationFailed(reason: "Dieser Eintrag lässt sich nicht zusammen speichern."))
            }
            let before = captureSnapshot(for: command)
            createdObject = nil
            createdSeries = nil
            createdEvents = []
            let result = dispatch(command)
            guard case .success = result else {
                // Take back what this card already saved, so nothing is half done.
                undoManager.rollback(.multiple(done.reversed()), context: modelContext)
                _ = persist()
                return result
            }
            if let snapshot = undoSnapshot(before: before) { done.append(snapshot) }
        }
        NotificationScheduler.shared.rescheduleAll(modelContext: modelContext)
        WidgetBridge.refresh(modelContext: modelContext)
        // Later entries are taken back first.
        undoManager.register(.multiple(done.reversed()), label: label)
        // Overlaps were on the card, line by line.
        return .success(warning: nil)
    }

    // MARK: - Undo capture

    /// German label for the undo toast; nil means the command is not undoable.
    private func undoLabel(for command: DONNACommand) -> String? {
        switch command {
        // The name is part of the label: „doch nicht" in the chat names what it takes back.
        case .createTask(let title, _, _, _, _, _, _): return "Aufgabe „\(title)“ erstellt"
        case .updateTask(let id, _):    return "Aufgabe\(name(task: id)) geändert"
        case .completeTask(let id):     return "Aufgabe\(name(task: id)) erledigt"
        case .reopenTask:               return "Aufgabe wieder offen"
        case .deleteTask(let id):       return "Aufgabe\(name(task: id)) gelöscht"
        case .createEvent(let title, _, _, _, _, _, _, _, _, _): return "Termin „\(title)“ erstellt"
        case .createEvents:             return "Termine erstellt"
        case .batch(let commands):
            let labels = commands.compactMap { undoLabel(for: $0) }
            // Several routines paused at once after days away (run 3).
            if labels.count > 1, labels.allSatisfy({ $0 == "Routine pausiert" }) { return "Routinen pausiert" }
            return labels.joined(separator: ", ")
        case .countAsRoutine:           return "Als Routine eingetragen"
        case .planRoutineOnce:          return "Für diesen Tag eingetragen"
        case .updateEvent(let id, _):   return "Termin\(name(event: id)) geändert"
        case .deleteEvent(let id):      return "Termin\(name(event: id)) gelöscht"
        case .createEventSeries, .repeatEvent: return "Terminserie erstellt"
        case .deleteEventSeries:        return "Terminserie gelöscht"
        case .updateEventSeries:        return "Terminserie geändert"
        case .createRoutine:            return "Routine erstellt"
        case .updateRoutine(let id, _, _, _, _, _, _, _, _, _, _, _, _): return "Routine\(name(routine: id)) geändert"
        case .setRoutineActive(_, let active): return active ? "Routine fortgesetzt" : "Routine pausiert"
        case .deleteRoutine(let id):    return "Routine\(name(routine: id)) gelöscht"
        case .completeOccurrence(let id, _): return name(occurrence: id).map { "\($0) erledigt" } ?? "Routine erledigt"
        case .completeOccurrences:      return "Routine erledigt"
        case .shrinkOccurrence:         return "Heute klein"
        case .reopenOccurrence:         return "Routine wieder offen"
        case .skipOccurrence(let id, _): return name(occurrence: id).map { "\($0) übersprungen" } ?? "Routine übersprungen"
        case .skipOccurrences:          return "Routine übersprungen"
        // One day moved, not the routine (R1-21).
        case .rescheduleOccurrence(let id, _, _): return name(occurrence: id).map { "\($0) verschoben" } ?? "Routine verschoben"
        case .moveToTomorrow:           return "Auf morgen gelegt"
        case .setSleepWindow:           return "Schlaffenster gesetzt"
        case .startRecoveryDay:         return "Erholungstag"
        case .keepSkyFind: return nil
        case .confirmPreference,
             .setExplicitPreference:    return "Präferenz gespeichert"
        case .deleteLearnedItem:        return "Präferenz gelöscht"
        case .activateContextMode:      return "Kontextmodus aktiviert"
        case .deactivateContextMode:    return "Kontextmodus beendet"
        case .purgeOrphanedOccurrences, .extendEventSeries, .extendRoutineOccurrences,
             .rememberNotes, .importBackup, .resolveHint, .deleteMessages, .postUserMessage, .postAssistantMessage, .markAssistantMessagesRead,
             .clearChatHistory, .dismissBriefing, .undo:
            return nil
        }
    }

    private func name(task id: UUID) -> String { fetchAll(DONNATask.self).first { $0.id == id }.map { " „\($0.title)“" } ?? "" }
    private func name(event id: UUID) -> String { fetchAll(CalendarEvent.self).first { $0.id == id }.map { " „\($0.title)“" } ?? "" }
    private func name(routine id: UUID) -> String { fetchAll(Routine.self).first { $0.id == id }.map { " „\($0.title)“" } ?? "" }
    private func name(occurrence id: UUID) -> String? { fetchAll(RoutineOccurrence.self).first { $0.id == id }.map { "„\($0.title)“" } }

    /// State the command is about to change. Creates return nil here — their undo is
    /// "delete the new object", registered from `createdObject` after dispatch.
    private func captureSnapshot(for command: DONNACommand) -> DONNASnapshot? {
        switch command {
        case let .updateTask(id, _), let .completeTask(id), let .reopenTask(id), let .deleteTask(id):
            return fetchAll(DONNATask.self).first { $0.id == id }.map { .task($0.snapshot()) }

        case let .updateEvent(id, _), let .deleteEvent(id), let .repeatEvent(id, _, _):
            return fetchAll(CalendarEvent.self).first { $0.id == id }.map { .calendarEvent($0.snapshot()) }

        case let .deleteEventSeries(seriesID, _):
            // Whole series: deleted instances come back and the survivors get their recurrence back.
            return .calendarEvents(fetchAll(CalendarEvent.self).filter { $0.seriesID == seriesID }.map { $0.snapshot() })

        case let .updateEventSeries(id, _):
            let all = fetchAll(CalendarEvent.self)
            guard let seriesID = all.first(where: { $0.id == id })?.seriesID else { return nil }
            return .calendarEvents(all.filter { $0.seriesID == seriesID }.map { $0.snapshot() })

        case let .updateRoutine(id, _, _, _, _, _, _, _, _, _, _, _, _), let .planRoutineOnce(id, _, _, _), let .deleteRoutine(id), let .setRoutineActive(id, _):
            guard let routine = fetchAll(Routine.self).first(where: { $0.id == id }) else { return nil }
            return .routine(routine.snapshot(), occurrences: routine.occurrences.map { $0.snapshot() })

        case let .completeOccurrence(id, _):
            // Completing also retires stale siblings — snapshot the whole routine's set.
            let all = fetchAll(RoutineOccurrence.self)
            guard let occ = all.first(where: { $0.id == id }) else { return nil }
            let siblings = occ.routine.map { r in all.filter { $0.routine?.id == r.id } } ?? [occ]
            return .occurrences(siblings.map { $0.snapshot() })

        case let .completeOccurrences(ids):
            let all = fetchAll(RoutineOccurrence.self)
            let routines = Set(all.filter { ids.contains($0.id) }.compactMap { $0.routine?.id })
            return .occurrences(all.filter { $0.routine.map { routines.contains($0.id) } == true }.map { $0.snapshot() })

        case let .skipOccurrence(id, _), let .rescheduleOccurrence(id, _, _), let .reopenOccurrence(id):
            return fetchAll(RoutineOccurrence.self).first { $0.id == id }.map { .occurrences([$0.snapshot()]) }

        case let .countAsRoutine(occurrenceID, eventID, _, _, _):
            let occ = fetchAll(RoutineOccurrence.self).filter { $0.id == occurrenceID }.map { $0.snapshot() }
            let event = fetchAll(CalendarEvent.self).first { $0.id == eventID }.map { DONNASnapshot.calendarEvent($0.snapshot()) }
            return .multiple([.occurrences(occ)] + [event].compactMap { $0 })

        case let .skipOccurrences(ids), let .moveToTomorrow(ids):
            return .occurrences(fetchAll(RoutineOccurrence.self).filter { ids.contains($0.id) }.map { $0.snapshot() })

        case let .confirmPreference(key, _), let .setExplicitPreference(key, _), let .deleteLearnedItem(key):
            let previous = fetchAll(Preference.self).first { $0.key == key }
            return .preference(key: key, previous: previous?.snapshot())

        case .activateContextMode, .deactivateContextMode:
            return .contextModes(fetchAll(ContextMode.self).map { $0.snapshot() })

        case let .startRecoveryDay(date):
            let key = Self.recoveryKey(for: date)
            let previous = fetchAll(Preference.self).first { $0.key == key }
            let day = fetchAll(RoutineOccurrence.self).filter { Calendar.current.isDate($0.scheduledDate, inSameDayAs: date) }
            return .multiple([
                .preference(key: key, previous: previous?.snapshot()),
                .occurrences(day.map { $0.snapshot() })
            ])

        default:
            return nil
        }
    }

    private func fetchAll<T: PersistentModel>(_ type: T.Type) -> [T] {
        (try? modelContext.fetch(FetchDescriptor<T>())) ?? []
    }

    // MARK: - Dispatch

    private func dispatch(_ command: DONNACommand) -> CommandResult {
        switch command {
        case .batch:
            // Handled in execute(): never nested, never on its own.
            return .failure(.validationFailed(reason: "Dieser Eintrag lässt sich nicht zusammen speichern."))
        case let .createTask(title, dueDate, priority, notes, dueTimeIncluded, blockedBy, windowStart):
            return handleCreateTask(title: title, dueDate: dueDate, priority: priority, notes: notes, dueTimeIncluded: dueTimeIncluded, blockedBy: blockedBy, windowStart: windowStart)
        case let .updateTask(id, changes):
            return handleUpdateTask(id: id, changes: changes)
        case let .completeTask(id):
            return handleCompleteTask(id: id)
        case let .reopenTask(id):
            return handleUpdateTask(id: id, changes: TaskChanges(status: .set(.open)))
        case let .deleteTask(id):
            return handleDeleteTask(id: id)

        case let .createEvent(title, start, end, locked, notes, isAnnual, prepMinutes, allowsSleepHours, category, location):
            return handleCreateEvent(title: title, start: start, end: end, locked: locked, notes: notes, isAnnual: isAnnual, prepMinutes: prepMinutes, allowsSleepHours: allowsSleepHours, category: category, location: location)
        case let .updateEvent(id, changes):
            return handleUpdateEvent(id: id, changes: changes)
        case let .deleteEvent(id):
            return handleDeleteEvent(id: id)
        case let .createEventSeries(title, start, end, locked, notes, recurrence, allowsSleepHours, location):
            return handleCreateEventSeries(title: title, start: start, end: end, locked: locked, notes: notes, recurrence: recurrence, allowsSleepHours: allowsSleepHours, location: location)
        case let .repeatEvent(id, changes, recurrence):
            return handleRepeatEvent(id: id, changes: changes, recurrence: recurrence)
        case let .deleteEventSeries(seriesID, from):
            return handleDeleteEventSeries(seriesID: seriesID, from: from)
        case let .updateEventSeries(id, changes):
            return handleUpdateEventSeries(from: id, changes: changes)
        case .extendEventSeries:
            return handleExtendEventSeries()
        case .extendRoutineOccurrences:
            return handleExtendRoutineOccurrences()

        case let .createRoutine(definition):
            return handleCreateRoutine(definition: definition)
        case let .updateRoutine(id, title, frequency, preferredTimeOfDay, durationMinutes, category, weekdays, isFlexible, dayPart, intervalDays, startDate, kind, extraTimes):
            return handleUpdateRoutine(id: id, title: title, frequency: frequency, preferredTimeOfDay: preferredTimeOfDay,
                                       durationMinutes: durationMinutes, category: category, weekdays: weekdays, isFlexible: isFlexible, dayPart: dayPart, intervalDays: intervalDays, startDate: startDate, kind: kind, extraTimes: extraTimes)
        case let .setRoutineActive(id, active):
            return handleSetRoutineActive(id: id, active: active)
        case let .deleteRoutine(id):
            return handleDeleteRoutine(id: id)
        case let .completeOccurrences(ids):
            for id in ids { _ = handleCompleteOccurrence(id: id, minutes: nil) }
            return persist()
        case let .shrinkOccurrence(id, minutes):
            guard let occ = fetchAll(RoutineOccurrence.self).first(where: { $0.id == id }) else { return .failure(.notFound(id: id)) }
            occ.minutesOverride = minutes
            return persist()
        case let .completeOccurrence(id, minutes):
            return handleCompleteOccurrence(id: id, minutes: minutes)
        case let .reopenOccurrence(id):
            return handleReopenOccurrence(id: id)
        case let .skipOccurrence(id, reason):
            return handleSkipOccurrence(id: id, reason: reason)
        case let .rescheduleOccurrence(id, newDate, place):
            return handleRescheduleOccurrence(id: id, newDate: newDate, place: place)
        case .purgeOrphanedOccurrences:
            return handlePurgeOrphanedOccurrences()

        case let .setSleepWindow(bedtime, wakeTime, isProtected):
            return handleSetSleepWindow(bedtime: bedtime, wakeTime: wakeTime, isProtected: isProtected)
        case let .startRecoveryDay(date):
            return handleStartRecoveryDay(date: date)

        case let .confirmPreference(key, value):
            return handleConfirmPreference(key: key, value: value)
        case let .setExplicitPreference(key, value), let .keepSkyFind(key, value):
            return handleSetExplicitPreference(key: key, value: value)
        case let .deleteLearnedItem(key):
            return handleDeleteLearnedItem(key: key)
        case let .rememberNotes(notes):
            return handleRememberNotes(notes)

        case let .activateContextMode(name, until):
            return handleActivateContextMode(name: name, until: until)
        case .deactivateContextMode:
            return handleDeactivateContextMode()

        case let .postUserMessage(content, isLocalOnly):
            return handlePostUserMessage(content: content, isLocalOnly: isLocalOnly)
        case let .postAssistantMessage(content, outputType, isBriefing, isLocalOnly, actionsJSON, tab):
            return handlePostAssistantMessage(content: content, outputType: outputType, isBriefing: isBriefing, isLocalOnly: isLocalOnly, actionsJSON: actionsJSON, tab: tab)
        case let .deleteMessages(id):
            let messages = fetchAll(ChatMessage.self)
            guard let first = messages.first(where: { $0.id == id }) else { return .failure(.notFound(id: id)) }
            for message in messages where message.id == id || message.timestamp > first.timestamp { modelContext.delete(message) }
            return persist()
        case let .resolveHint(id):
            fetchAll(ChatMessage.self).first { $0.id == id }?.actionsJSON = nil
            return persist()
        case let .countAsRoutine(occurrenceID, eventID, title, start, minutes):
            guard let occ = fetchAll(RoutineOccurrence.self).first(where: { $0.id == occurrenceID }) else { return .failure(.notFound(id: occurrenceID)) }
            occ.scheduledDate = start
            occ.status = .scheduled
            occ.minutesOverride = minutes
            occ.titleOverride = title.lowercased() == occ.routine?.title.lowercased() ? nil : title
            if let event = fetchAll(CalendarEvent.self).first(where: { $0.id == eventID }) {
                occ.place = event.location
                modelContext.delete(event)
            }
            return persist()
        case let .planRoutineOnce(routineID, title, start, minutes):
            guard let routine = fetchAll(Routine.self).first(where: { $0.id == routineID }) else { return .failure(.notFound(id: routineID)) }
            let occ = routine.occurrences.first { $0.status == .scheduled && Calendar.current.isDate($0.scheduledDate, inSameDayAs: start) } ?? {
                let new = RoutineOccurrence(routine: routine, scheduledDate: start)
                modelContext.insert(new)
                return new
            }()
            occ.scheduledDate = start
            occ.minutesOverride = minutes
            occ.titleOverride = title.lowercased() == routine.title.lowercased() ? nil : title
            return persist()
        case let .createEvents(title, slots):
            let events = slots.map { CalendarEvent(title: title, startTime: $0.start, endTime: $0.end) }
            events.forEach(modelContext.insert)
            createdEvents = events.map(\.id)
            return persist()
        case let .moveToTomorrow(ids):
            for occ in fetchAll(RoutineOccurrence.self) where ids.contains(occ.id) {
                occ.scheduledDate = Calendar.current.date(byAdding: .day, value: 1, to: occ.scheduledDate) ?? occ.scheduledDate
                occ.status = .scheduled
                occ.skippedReason = nil
            }
            return persist()
        case let .skipOccurrences(ids):
            for occ in fetchAll(RoutineOccurrence.self) where ids.contains(occ.id) && occ.status == .scheduled {
                occ.status = .skipped
                if let routine = occ.routine { settleDue(routine, from: now()) }
            }
            return persist()
        case .markAssistantMessagesRead:
            return handleMarkAssistantMessagesRead()
        case .clearChatHistory:
            return handleClearChatHistory()
        case let .dismissBriefing(id):
            return handleDismissBriefing(id: id)

        case let .importBackup(backup, replace):
            return handleImportBackup(backup, replace: replace)
        case .undo:
            return handleUndo()
        }
    }

    // MARK: - Persistence

    /// Saves pending changes and reports the outcome honestly. On failure the context is
    /// rolled back so a half-applied mutation cannot be picked up by a later save.
    private func persist(warning: String? = nil) -> CommandResult {
        do {
            try modelContext.save()
            return .success(warning: warning)
        } catch {
            modelContext.rollback()
            #if DEBUG
            print("[DEBUG] CommandHandler: save failed — \(error)")
            #endif
            return .failure(.validationFailed(reason: "Änderung konnte nicht gespeichert werden."))
        }
    }

    // MARK: - Task Handlers

    private func handleCreateTask(title: String, dueDate: Date?, priority: Priority, notes: String?, dueTimeIncluded: Bool, blockedBy: UUID?, windowStart: Date?) -> CommandResult {
        let window = dueDate == nil ? nil : windowStart
        let task = DONNATask(title: title, notes: notes, dueDate: dueDate, dueTimeIncluded: dueTimeIncluded && dueDate != nil && window == nil, priority: priority)
        task.blockedByTaskId = blockedBy
        task.windowStart = window
        modelContext.insert(task)
        createdObject = (.task, task.id)
        return persist()
    }

    private func handleUpdateTask(id: UUID, changes: TaskChanges) -> CommandResult {
        guard let all = try? modelContext.fetch(FetchDescriptor<DONNATask>()),
              let task = all.first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        if case .set(let v) = changes.title { task.title = v }
        switch changes.notes {
        case .set(let v): task.notes = v
        case .clear:      task.notes = nil
        case .unchanged:  break
        }
        if case .set(let v) = changes.status {
            task.status = v
            if v == .open { task.completedAt = nil }
        }
        switch changes.dueDate {
        case .set(let v): task.dueDate = v
        case .clear:      task.dueDate = nil; task.dueTimeIncluded = false; task.windowStart = nil
        case .unchanged:  break
        }
        if case .set(let v) = changes.dueTimeIncluded { task.dueTimeIncluded = v }
        switch changes.windowStart {
        case .set(let v): if task.dueDate != nil { task.windowStart = v; task.dueTimeIncluded = false }
        case .clear:      task.windowStart = nil
        case .unchanged:  break
        }
        if case .set(let v) = changes.priority { task.priority = v }
        switch changes.blockedBy {
        case .set(let v):
            guard v == task.blockedByTaskId || DONNATask.possibleBlockers(for: id, in: all).contains(where: { $0.id == v }) else {
                return .failure(.validationFailed(reason: "Aufgaben können nur eine Stufe tief voneinander abhängen."))
            }
            task.blockedByTaskId = v
        case .clear:      task.blockedByTaskId = nil
        case .unchanged:  break
        }
        return persist()
    }

    private func handleCompleteTask(id: UUID) -> CommandResult {
        guard let all = try? modelContext.fetch(FetchDescriptor<DONNATask>()),
              let task = all.first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        task.status = .completed
        task.completedAt = now()
        return persist()
    }

    private func handleDeleteTask(id: UUID) -> CommandResult {
        guard let all = try? modelContext.fetch(FetchDescriptor<DONNATask>()),
              let task = all.first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        modelContext.delete(task)
        return persist()
    }

    // MARK: - Calendar Handlers

    /// For conflict checks: also what is in the other calendars.
    private func busyEvents() -> [CalendarEvent] { fetchEvents() + ExternalCalendars.shared.events }

    private func fetchEvents() -> [CalendarEvent] {
        (try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []
    }

    private func fetchSleepWindows() -> [SleepWindow] {
        (try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []
    }

    private func handleCreateEvent(title: String, start: Date, end: Date, locked: Bool, notes: String?, isAnnual: Bool = false, prepMinutes: Int? = nil, allowsSleepHours: Bool = false, category: RoutineCategory? = nil, location: String? = nil) -> CommandResult {
        let cal = Calendar.current
        let actualLocked = locked || isAnnual
        let actualStart: Date
        let actualEnd: Date
        if isAnnual {
            actualStart = cal.startOfDay(for: start)
            actualEnd   = cal.date(bySettingHour: 23, minute: 59, second: 0, of: start) ?? start
        } else {
            actualStart = start
            actualEnd   = end
        }
        let conflicts = conflictDetector.checkTimedEvent(
            start: actualStart,
            end: actualEnd,
            against: busyEvents(),
            sleepWindows: allowsSleepHours ? [] : fetchSleepWindows()
        )
        if let reason = conflicts.blockReason { return .blocked(reason: reason) }

        let event = CalendarEvent(title: title, startTime: actualStart, endTime: actualEnd, isLocked: actualLocked, isAnnual: isAnnual, notes: notes)
        if let prepMinutes, prepMinutes > 0, !isAnnual { event.prepTimeMinutes = prepMinutes }
        event.location = location
        event.categoryRaw = category.flatMap { $0 == .custom ? nil : $0.rawValue }
        modelContext.insert(event)
        createdObject = (.calendarEvent, event.id)
        return persist(warning: conflicts.overlapWarning)
    }

    private func handleUpdateEvent(id: UUID, changes: EventChanges) -> CommandResult {
        guard let all = try? modelContext.fetch(FetchDescriptor<CalendarEvent>()),
              let event = all.first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }

        // Re-check only when the event is being moved — an edit that leaves the time window
        // alone must not be blocked by a conflict that was already accepted.
        var newStart = event.startTime
        var newEnd = event.endTime
        var timesChanged = false
        if case .set(let v) = changes.startTime { newStart = v; timesChanged = true }
        if case .set(let v) = changes.endTime   { newEnd   = v; timesChanged = true }

        var conflicts = ConflictResult.none
        if timesChanged, newStart != event.startTime || newEnd != event.endTime {
            conflicts = conflictDetector.checkTimedEvent(
                start: newStart,
                end: newEnd,
                against: all + ExternalCalendars.shared.events,
                sleepWindows: changes.allowsSleepHours ? [] : fetchSleepWindows(),
                excludingEventId: event.id
            )
            if let reason = conflicts.blockReason { return .blocked(reason: reason) }
        }

        if case .set(let v) = changes.title { event.title = v }
        if case .set(let v) = changes.startTime { event.startTime = v }
        if case .set(let v) = changes.endTime { event.endTime = v }
        if case .set(let v) = changes.isLocked { event.isLocked = v }
        if case .set(let v) = changes.isAnnual { event.isAnnual = v }
        switch changes.prepTimeMinutes {
        case .set(let v): event.prepTimeMinutes = v > 0 ? v : nil
        case .clear:      event.prepTimeMinutes = nil
        case .unchanged:  break
        }
        switch changes.location {
        case .set(let v): event.location = v
        case .clear:      event.location = nil
        case .unchanged:  break
        }
        switch changes.notes {
        case .set(let v): event.notes = v
        case .clear:      event.notes = nil
        case .unchanged:  break
        }
        return persist(warning: conflicts.overlapWarning)
    }

    private func handleDeleteEvent(id: UUID) -> CommandResult {
        guard let all = try? modelContext.fetch(FetchDescriptor<CalendarEvent>()),
              let event = all.first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        modelContext.delete(event)
        return persist()
    }

    // MARK: - Event Series Handlers

    private static func seriesGeneratedUntilKey(_ id: UUID) -> String { "event_series_until_\(id.uuidString)" }

    /// Inserts instances of a series from `first` (inclusive) every `recurrence.intervalWeeks`
    /// up to the horizon. Instances that would land in a protected sleep window are skipped.
    /// Returns (created, skipped, overlapping).
    private func materializeSeries(
        seriesID: UUID, title: String, first: Date, duration: TimeInterval, locked: Bool,
        notes: String?, recurrence: EventRecurrence, horizon: Date, prepMinutes: Int? = nil, allowsSleepHours: Bool = false, location: String? = nil
    ) -> (created: Int, skipped: Int, overlaps: Int) {
        let cal = Calendar.current
        var created = 0, skipped = 0, overlaps = 0
        var start = first
        var lastGenerated: Date?
        let sleep = allowsSleepHours ? [] : fetchSleepWindows()
        // Once, not per instance: the new ones are weeks apart and cannot overlap each other.
        let existing = busyEvents()
        while start <= horizon {
            let end = start.addingTimeInterval(duration)
            let check = conflictDetector.checkTimedEvent(start: start, end: end, against: existing, sleepWindows: sleep)
            if check.blockReason != nil {
                skipped += 1
            } else {
                if check.overlapWarning != nil { overlaps += 1 }
                let event = CalendarEvent(title: title, startTime: start, endTime: end, isLocked: locked, notes: notes)
                event.seriesID = seriesID
                event.recurrenceRaw = recurrence.rawValue
                event.prepTimeMinutes = prepMinutes
                event.location = location
                modelContext.insert(event)
                created += 1
            }
            lastGenerated = start
            guard let next = cal.date(byAdding: .weekOfYear, value: recurrence.intervalWeeks, to: start) else { break }
            start = next
        }
        if let lastGenerated {
            UserDefaults.standard.set(lastGenerated.timeIntervalSince1970, forKey: Self.seriesGeneratedUntilKey(seriesID))
        }
        return (created, skipped, overlaps)
    }

    private func seriesHorizon(from date: Date? = nil) -> Date {
        let date = date ?? now()
        return Calendar.current.date(byAdding: .weekOfYear, value: Self.eventSeriesHorizonWeeks, to: date) ?? date
    }

    private func handleCreateEventSeries(title: String, start: Date, end: Date, locked: Bool, notes: String?, recurrence: EventRecurrence, allowsSleepHours: Bool = false, location: String? = nil) -> CommandResult {
        guard end > start else { return .failure(.validationFailed(reason: "Ende liegt vor dem Beginn.")) }
        let seriesID = UUID()
        let result = materializeSeries(
            seriesID: seriesID, title: title, first: start, duration: end.timeIntervalSince(start),
            locked: locked, notes: notes, recurrence: recurrence,
            horizon: max(seriesHorizon(), start), allowsSleepHours: allowsSleepHours, location: location
        )
        guard result.created > 0 else {
            modelContext.rollback()
            return .blocked(reason: "Alle Termine dieser Serie lägen in deinem Schlaffenster.")
        }
        createdSeries = seriesID

        var hints: [String] = []
        if result.overlaps > 0 {
            hints.append(result.overlaps == 1
                ? "Ein Termin der Serie überschneidet sich mit einem anderen Termin."
                : "\(result.overlaps) Termine der Serie überschneiden sich mit anderen Terminen.")
        }
        if result.skipped > 0 {
            hints.append(result.skipped == 1
                ? "Ein Termin lag im Schlaffenster und wurde ausgelassen."
                : "\(result.skipped) Termine lagen im Schlaffenster und wurden ausgelassen.")
        }
        return persist(warning: hints.isEmpty ? nil : hints.joined(separator: " "))
    }

    private func handleRepeatEvent(id: UUID, changes: EventChanges, recurrence: EventRecurrence) -> CommandResult {
        let updated = handleUpdateEvent(id: id, changes: changes)
        guard case .success(let warning) = updated else { return updated }
        guard let event = fetchEvents().first(where: { $0.id == id }), event.seriesID == nil, !event.isAnnual, !event.spansWholeDay else {
            return .failure(.validationFailed(reason: "Dieser Termin kann keine Serie werden."))
        }
        let seriesID = UUID()
        event.seriesID = seriesID
        event.recurrenceRaw = recurrence.rawValue
        let cal = Calendar.current
        let today = cal.startOfDay(for: now())
        var next = event.startTime
        repeat {
            guard let later = cal.date(byAdding: .weekOfYear, value: recurrence.intervalWeeks, to: next) else { break }
            next = later
        } while next < today
        _ = materializeSeries(
            seriesID: seriesID, title: event.title, first: next, duration: event.endTime.timeIntervalSince(event.startTime),
            locked: event.isLocked, notes: event.notes, recurrence: recurrence, horizon: max(seriesHorizon(), next),
            prepMinutes: event.prepTimeMinutes, allowsSleepHours: changes.allowsSleepHours, location: event.location)
        createdSeries = seriesID
        return persist(warning: warning)
    }

    private func handleDeleteEventSeries(seriesID: UUID, from: Date) -> CommandResult {
        let cutoff = Calendar.current.startOfDay(for: from)
        let series = fetchEvents().filter { $0.seriesID == seriesID }
        guard !series.isEmpty else { return .failure(.notFound(id: seriesID)) }
        for event in series {
            if event.startTime >= cutoff {
                modelContext.delete(event)
            } else {
                event.recurrenceRaw = nil   // series ends here, nothing gets re-generated
            }
        }
        return persist()
    }

    private func handleUpdateEventSeries(from id: UUID, changes: EventChanges) -> CommandResult {
        let cal = Calendar.current
        let all = fetchEvents()
        guard let edited = all.first(where: { $0.id == id }), let seriesID = edited.seriesID else { return .failure(.notFound(id: id)) }
        var start = edited.startTime, end = edited.endTime
        if case .set(let v) = changes.startTime { start = v }
        if case .set(let v) = changes.endTime { end = v }
        guard end > start else { return .failure(.validationFailed(reason: "Ende liegt vor dem Beginn.")) }

        // „From Tuesday to Thursday" moves every instance by the same number of days.
        let dayShift = cal.dateComponents([.day], from: cal.startOfDay(for: edited.startTime), to: cal.startOfDay(for: start)).day ?? 0
        let clock = cal.dateComponents([.hour, .minute], from: start)
        let length = end.timeIntervalSince(start)
        let moves = start != edited.startTime || end != edited.endTime
        let others = all.filter { $0.seriesID != seriesID }
        let sleep = changes.allowsSleepHours ? [] : fetchSleepWindows()
        let cutoff = edited.startTime

        var overlaps = 0
        for event in all where event.seriesID == seriesID && event.startTime >= cutoff {
            if moves {
                guard let day = cal.date(byAdding: .day, value: dayShift, to: event.startTime),
                      let newStart = cal.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0, second: 0, of: day) else { continue }
                let newEnd = newStart.addingTimeInterval(length)
                let check = conflictDetector.checkTimedEvent(start: newStart, end: newEnd, against: others, sleepWindows: sleep)
                if let reason = check.blockReason {
                    modelContext.rollback()
                    return .blocked(reason: reason)
                }
                if check.overlapWarning != nil { overlaps += 1 }
                event.startTime = newStart
                event.endTime = newEnd
            }
            if case .set(let v) = changes.title { event.title = v }
            if case .set(let v) = changes.isLocked { event.isLocked = v }
            switch changes.prepTimeMinutes {
            case .set(let v): event.prepTimeMinutes = v > 0 ? v : nil
            case .clear:      event.prepTimeMinutes = nil
            case .unchanged:  break
            }
            switch changes.location {
            case .set(let v): event.location = v
            case .clear:      event.location = nil
            case .unchanged:  break
            }
            switch changes.notes {
            case .set(let v): event.notes = v
            case .clear:      event.notes = nil
            case .unchanged:  break
            }
        }
        let key = Self.seriesGeneratedUntilKey(seriesID)
        if dayShift != 0, let until = UserDefaults.standard.object(forKey: key) as? Double,
           let shifted = cal.date(byAdding: .day, value: dayShift, to: Date(timeIntervalSince1970: until)) {
            UserDefaults.standard.set(shifted.timeIntervalSince1970, forKey: key)
        }
        let warning = overlaps == 0 ? nil : overlaps == 1
            ? "Ein Termin der Serie überschneidet sich mit einem anderen Termin."
            : "\(overlaps) Termine der Serie überschneiden sich mit anderen Terminen."
        return persist(warning: warning)
    }

    private func handleExtendEventSeries() -> CommandResult {
        let running = fetchEvents().filter { $0.seriesID != nil && $0.recurrence != nil }
        let groups = Dictionary(grouping: running) { $0.seriesID! }
        let horizon = seriesHorizon()
        let cal = Calendar.current
        var changed = false
        for (seriesID, events) in groups {
            guard let latest = events.max(by: { $0.startTime < $1.startTime }),
                  let recurrence = latest.recurrence else { continue }
            // Continue from the last *generated* date, not the last existing instance, so a
            // deleted single occurrence at the end of the series is not re-created.
            let stored = UserDefaults.standard.object(forKey: Self.seriesGeneratedUntilKey(seriesID)) as? Double
            let anchor = max(latest.startTime, stored.map { Date(timeIntervalSince1970: $0) } ?? latest.startTime)
            // Step in whole intervals from an existing instance: the stored date can be a few
            // days off after a moved series was undone, the weekday must not follow it.
            var next = latest.startTime
            repeat {
                guard let later = cal.date(byAdding: .weekOfYear, value: recurrence.intervalWeeks, to: next) else { break }
                next = later
            } while cal.startOfDay(for: next) <= cal.startOfDay(for: anchor)
            guard next > latest.startTime, next <= horizon else { continue }
            let result = materializeSeries(
                seriesID: seriesID, title: latest.title,
                first: cal.date(bySettingHour: cal.component(.hour, from: latest.startTime),
                                minute: cal.component(.minute, from: latest.startTime), second: 0, of: next) ?? next,
                duration: latest.endTime.timeIntervalSince(latest.startTime),
                locked: latest.isLocked, notes: latest.notes, recurrence: recurrence, horizon: horizon, prepMinutes: latest.prepTimeMinutes,
                // Whoever put the series there wanted that time.
                allowsSleepHours: conflictDetector.checkTimedEvent(start: latest.startTime, end: latest.endTime, against: [], sleepWindows: fetchSleepWindows()).isBlocked,
                location: latest.location
            )
            changed = changed || result.created > 0
        }
        return changed ? persist() : .success()
    }

    private func handleExtendRoutineOccurrences() -> CommandResult {
        let now = self.now()
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        guard let horizon = cal.date(byAdding: .day, value: 30, to: today) else { return .success() }
        var inserted = 0
        for routine in fetchAll(Routine.self) where routine.isActive {
            if routine.kind == .due {
                settleDue(routine)
                inserted += 1
                continue
            }
            if routine.kind == .must {
                // Yesterday's is over: nothing is made up for, nothing is asked.
                for occ in routine.occurrences where occ.status == .scheduled && occ.scheduledDate < today {
                    occ.status = .skipped
                    inserted += 1
                }
            }
            let existing = Set(routine.occurrences.map { cal.startOfDay(for: $0.scheduledDate) })
            // Only fill forward from the last generated day, so skipped/deleted past days
            // are not resurrected.
            let last = routine.occurrences.map(\.scheduledDate).max() ?? now
            let from = max(today, cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: last)) ?? today)
            guard from <= horizon else { continue }
            for occ in routineScheduler.generateOccurrences(for: routine, from: from, to: horizon, skipping: existing) {
                modelContext.insert(occ)
                inserted += 1
            }
        }
        return inserted > 0 ? persist() : .success()
    }

    // MARK: - Routine Handlers

    private func handleCreateRoutine(definition: RoutineDefinition) -> CommandResult {
        let routine = Routine(
            title: definition.title,
            frequency: definition.frequency,
            preferredTimeOfDay: definition.preferredTimeOfDay,
            durationMinutes: definition.durationMinutes,
            priority: definition.priority,
            category: definition.category,
            colorHex: definition.colorHex,
            maxSkipsBeforeWarning: definition.maxSkipsBeforeWarning,
            weekdays: definition.weekdays
        )
        routine.isFlexible = definition.isFlexible && definition.preferredTimeOfDay == nil
        routine.dayPartRaw = definition.dayPart?.rawValue
        if definition.intervalDays > 1 {
            routine.intervalDays = definition.intervalDays
            routine.intervalStart = now()
        }
        if let start = definition.startDate { routine.intervalStart = Calendar.current.startOfDay(for: start) }
        routine.kindRaw = definition.kind == .build ? nil : definition.kind.rawValue
        routine.extraTimes = definition.extraTimes
        modelContext.insert(routine)
        createdObject = (.routine, routine.id)
        let now = self.now()
        let end = Calendar.current.date(byAdding: .day, value: 30, to: now) ?? now
        if routine.kind == .due { settleDue(routine, next: definition.startDate ?? now) }
        for occ in routineScheduler.generateOccurrences(for: routine, from: now, to: end) {
            // A block that is already over today starts tomorrow, not as "missed". One that has
            // begun and is still running stays: it can be moved or finished like any other.
            if routine.preferredTimeOfDay != nil, occ.scheduledDate.addingTimeInterval(TimeInterval(max(routine.durationMinutes, 1) * 60)) <= now { continue }
            modelContext.insert(occ)
        }
        return persist()
    }

    private func handleUpdateRoutine(id: UUID, title: String, frequency: RoutineFrequency, preferredTimeOfDay: Date?, durationMinutes: Int? = nil, category: RoutineCategory? = nil, weekdays: [Int]? = nil, isFlexible: Bool? = nil, dayPart: DayPart? = nil, intervalDays: Int? = nil, startDate: Date? = nil, kind: RoutineKind? = nil, extraTimes: [Int]? = nil) -> CommandResult {
        guard let all = try? modelContext.fetch(FetchDescriptor<Routine>()),
              let routine = all.first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        let newMask = weekdays.map(Routine.mask) ?? routine.weekdayMask
        // Days, weekdays or another rhythm end „every n-th day"; nil alone leaves it as it is.
        let newInterval = frequency != .custom ? 0 : intervalDays ?? (weekdays?.isEmpty == false ? 0 : routine.intervalDays)
        let sameRhythm = routine.frequency == frequency && routine.intervalDays == newInterval && (newInterval > 1 || routine.weekdayMask == newMask)
        let newStart = startDate.map { Calendar.current.startOfDay(for: $0) }
            ?? (sameRhythm ? routine.intervalStart : newInterval > 1 ? RoutineScheduler.defaultStart(for: routine) : nil)
        let frequencyChanged = routine.frequency != frequency || routine.intervalDays != newInterval || routine.intervalStart != newStart
            || (frequency == .custom && newInterval < 2 && routine.weekdayMask != newMask)
        routine.weekdayMask = newMask
        routine.intervalDays = newInterval
        routine.intervalStart = newStart
        if let category { routine.category = category }
        routine.title = title
        routine.frequency = frequency
        let hadNoTime = routine.preferredTimeOfDay == nil
        routine.preferredTimeOfDay = preferredTimeOfDay
        // A fixed time ends the asking.
        if preferredTimeOfDay != nil { routine.isFlexible = false } else if let isFlexible { routine.isFlexible = isFlexible }
        if isFlexible != nil { routine.dayPartRaw = dayPart?.rawValue }
        if let durationMinutes {
            routine.durationMinutes = durationMinutes
        }
        // Move still-pending occurrences to the new preferred time so the change
        // is visible in the calendar, not only on future generations.
        if let preferred = preferredTimeOfDay {
            let cal = Calendar.current
            let comps = cal.dateComponents([.hour, .minute], from: preferred)
            for occ in routine.occurrences where occ.status == .scheduled && !occ.isCounted {
                if let moved = cal.date(bySettingHour: comps.hour ?? 0, minute: comps.minute ?? 0,
                                        second: 0, of: occ.scheduledDate) {
                    occ.scheduledDate = moved
                }
            }
        } else if !hadNoTime {
            // Times picked for single days stay when only title or length changed.
            // "No fixed time" is stored as midnight (see NotificationPlanner.hasTime).
            for occ in routine.occurrences where occ.status == .scheduled && !occ.isCounted {
                occ.scheduledDate = Calendar.current.startOfDay(for: occ.scheduledDate)
            }
        }
        let hadExtras = !routine.extraTimes.isEmpty, oldKind = routine.kind
        if let kind { routine.kindRaw = kind == .build ? nil : kind.rawValue }
        if let extraTimes { routine.extraTimes = extraTimes }
        if routine.kind != oldKind || routine.kind == .due || hadExtras || !routine.extraTimes.isEmpty {
            rebuildOccurrences(of: routine, next: startDate)
        } else if frequencyChanged {
            realignOccurrences(of: routine)
        }
        return persist()
    }

    /// Another kind or other times: what is still ahead is planned anew, what happened stays.
    private func rebuildOccurrences(of routine: Routine, next: Date? = nil) {
        let now = self.now()
        let today = Calendar.current.startOfDay(for: now)
        let open = routine.occurrences.filter { $0.status == .scheduled && !$0.isCounted && (routine.kind == .due || $0.scheduledDate >= today) }
        let current = open.map(\.scheduledDate).min()
        open.forEach(modelContext.delete)
        guard routine.isActive, let horizon = Calendar.current.date(byAdding: .day, value: 30, to: today) else { return }
        if routine.kind == .due { return settleDue(routine, ignoring: Set(open.map(\.id)), next: next ?? current.map { max($0, today) }) }
        let settled = Set(routine.occurrences.filter { $0.status != .scheduled }.map(\.scheduledDate))
        for occ in routineScheduler.generateOccurrences(for: routine, from: now, to: horizon)
        where (occ.scheduledDate > now || routine.preferredTimeOfDay == nil) && !settled.contains(occ.scheduledDate) {
            modelContext.insert(occ)
        }
    }

    /// „Wenn fällig“: exactly one open entry, `intervalDays` after the last time. Safe to call again.
    private func settleDue(_ routine: Routine, ignoring gone: Set<UUID> = [], next: Date? = nil, from base: Date? = nil) {
        guard routine.kind == .due, routine.isActive else { return }
        let cal = Calendar.current
        let all = routine.occurrences.filter { !gone.contains($0.id) && !$0.isDeleted }
        let open = all.filter { $0.status == .scheduled }.sorted { $0.scheduledDate < $1.scheduledDate }
        guard open.isEmpty else { return open.dropFirst().forEach(modelContext.delete) }
        let last = base ?? all.filter { $0.status != .scheduled }.map { $0.completedAt ?? $0.scheduledDate }.max()
        let counted = last.flatMap { cal.date(byAdding: .day, value: max(1, routine.intervalDays), to: $0) }
        let day = cal.startOfDay(for: next ?? counted ?? max(routine.intervalStart ?? .distantPast, now()))
        let time = routine.preferredTimeOfDay.map { cal.dateComponents([.hour, .minute], from: $0) }
        let date = time.flatMap { cal.date(bySettingHour: $0.hour ?? 0, minute: $0.minute ?? 0, second: 0, of: day) } ?? day
        modelContext.insert(RoutineOccurrence(routine: routine, scheduledDate: date))
    }

    /// After a frequency change: drops pending future days that no longer apply and adds the
    /// missing ones. Past and settled occurrences stay. A `.custom`
    /// routine without chosen days is left alone.
    private func realignOccurrences(of routine: Routine) {
        let now = self.now()
        guard routine.isActive, routine.frequency != .custom || routine.weekdayMask != 0 || routine.intervalDays > 1,
              let horizon = Calendar.current.date(byAdding: .day, value: 30, to: now) else { return }
        let existing = Set(routine.occurrences.map { Calendar.current.startOfDay(for: $0.scheduledDate) })
        let today = Calendar.current.startOfDay(for: now)
        for occ in routine.occurrences
        // Today's entry goes too while its time is still open.
        where occ.status == .scheduled && !occ.isCounted && (occ.scheduledDate > now || (occ.scheduledDate >= today && !NotificationPlanner.hasTime(occ)))
            && !routineScheduler.occursOn(date: occ.scheduledDate, routine: routine) {
            modelContext.delete(occ)
        }
        for occ in routineScheduler.generateOccurrences(for: routine, from: now, to: horizon, skipping: existing)
        where occ.scheduledDate > now {
            modelContext.insert(occ)
        }
    }

    private func handleSetRoutineActive(id: UUID, active: Bool) -> CommandResult {
        guard let routine = fetchAll(Routine.self).first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        routine.isActive = active
        if active {
            if routine.kind == .build, routine.extraTimes.isEmpty { realignOccurrences(of: routine) } else { rebuildOccurrences(of: routine) }
        } else {
            let today = Calendar.current.startOfDay(for: now())
            for occ in routine.occurrences where occ.status == .scheduled && occ.scheduledDate >= today {
                modelContext.delete(occ)
            }
        }
        return persist()
    }

    private func handleReopenOccurrence(id: UUID) -> CommandResult {
        guard let occ = fetchAll(RoutineOccurrence.self).first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        occ.status = .scheduled
        occ.completedAt = nil
        occ.skippedReason = nil
        if let routine = occ.routine { settleDue(routine) }
        return persist()
    }

    private func handleDeleteRoutine(id: UUID) -> CommandResult {
        guard let all = try? modelContext.fetch(FetchDescriptor<Routine>()),
              let routine = all.first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        modelContext.delete(routine)
        return persist()
    }

    private func handleCompleteOccurrence(id: UUID, minutes: Int?) -> CommandResult {
        guard let all = try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>()),
              let occ = all.first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        occ.status = .completed
        occ.completedAt = now()
        // Checked off while the learning block is running: the time so far.
        let learned = LearnStore.load().first { $0.id == id && $0.isRunning(at: now()) }?.focusMinutes(until: now())
        occ.actualMinutes = minutes ?? learned

        // Completing one occurrence means the routine has been caught up, so the other
        // past-due occurrences of the same routine are moot. Retiring them here keeps
        // them from piling up and re-firing ProactiveMonitor's consolidated proposal.
        // The filter mirrors detectForgottenRoutines' definition of "forgotten".
        if let routineID = occ.routine?.id {
            let now = self.now()
            let staleSiblings = all.filter {
                $0.id != occ.id
                    && $0.routine?.id == routineID
                    && $0.status == .scheduled
                    // Several times a day: the morning is not done because the evening is.
                    && $0.scheduledDate < (occ.kind != .build || occ.routine?.extraTimes.isEmpty == false ? Calendar.current.startOfDay(for: now) : now)
            }
            for sibling in staleSiblings {
                sibling.status = .skipped
                sibling.skippedReason = "automatisch übersprungen – Routine nachgeholt"
            }
        }
        if let routine = occ.routine { settleDue(routine, from: now()) }

        return persist()
    }

    private func handleSkipOccurrence(id: UUID, reason: String?) -> CommandResult {
        guard let all = try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>()),
              let occ = all.first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        occ.status = .skipped
        occ.skippedReason = reason
        if let routine = occ.routine { settleDue(routine, from: now()) }
        return persist()
    }

    private func handleRescheduleOccurrence(id: UUID, newDate: Date, place: FieldChange<String>) -> CommandResult {
        guard let all = try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>()),
              let occ = all.first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        // Still open, just later — as `.rescheduled` it lost its reminder and its place in „Heute".
        occ.scheduledDate = newDate
        occ.status = .scheduled
        switch place {
        case .set(let v): occ.place = v
        case .clear:      occ.place = nil
        case .unchanged:  break
        }
        return persist()
    }

    private func handlePurgeOrphanedOccurrences() -> CommandResult {
        let all = (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []
        let orphans = all.filter { $0.routine == nil }
        guard !orphans.isEmpty else { return .success() }
        for occ in orphans { modelContext.delete(occ) }
        return persist()
    }

    // MARK: - Recovery Handler

    static let recoveryKeyPrefix = "exhaustion_day_"
    static let recoverySkipReason = "Erholungstag – optional"

    static func recoveryKey(for date: Date) -> String {
        recoveryKeyPrefix + DateFormatter.isoDate.string(from: date)
    }

    private func handleStartRecoveryDay(date: Date) -> CommandResult {
        let key = Self.recoveryKey(for: date)
        if !fetchAll(Preference.self).contains(where: { $0.key == key }) {
            modelContext.insert(Preference(
                key: key,
                value: DateFormatter.isoDate.string(from: date),
                scope: .global,
                isActive: true,
                source: .explicit,
                confirmedAt: now()
            ))
        }
        // "Nicht-fixe" Routinen: everything except high priority becomes optional for the day.
        let cal = Calendar.current
        for occ in fetchAll(RoutineOccurrence.self)
        where occ.status == .scheduled
            && cal.isDate(occ.scheduledDate, inSameDayAs: date)
            // What has to be or stays open anyway is not the thing to drop.
            && occ.kind == .build
            && occ.routine?.priority != .high {
            occ.status = .skipped
            occ.skippedReason = Self.recoverySkipReason
        }
        return persist()
    }

    // MARK: - Sleep Handler

    private func handleSetSleepWindow(bedtime: Date, wakeTime: Date, isProtected: Bool) -> CommandResult {
        // The exact moment, not the day: the newest window counts, also after two changes in one day.
        if !TestEnvironment.isIsolated {
            BriefingTime.wakeTimeChanged(from: fetchSleepWindows().max { $0.date < $1.date }?.wakeTime, to: wakeTime)
        }
        let window = SleepWindow(date: now(), bedtime: bedtime, wakeTime: wakeTime, isProtected: isProtected)
        modelContext.insert(window)
        createdObject = (.sleepWindow, window.id)
        return persist()
    }

    // MARK: - Preference & Profile Handlers

    private func handleConfirmPreference(key: String, value: String) -> CommandResult {
        let updater = ProfileUpdater(context: modelContext)
        updater.confirmPreference(key: key, value: value)
        return .success()
    }

    /// Upserts a user-provided preference (source: .explicit) — e.g. from onboarding
    /// or Settings. Unlike confirmPreference (source: .observed), these are treated as
    /// manual entries and are not removed by the "beobachtete Präferenzen löschen" reset.
    private func handleSetExplicitPreference(key: String, value: String) -> CommandResult {
        let all = (try? modelContext.fetch(FetchDescriptor<Preference>())) ?? []
        if let existing = all.first(where: { $0.key == key }) {
            existing.value = value
            existing.scope = .global
            existing.source = .explicit
            existing.isActive = true
            existing.confirmedAt = now()
        } else {
            modelContext.insert(Preference(
                key: key,
                value: value,
                scope: .global,
                isActive: true,
                source: .explicit,
                confirmedAt: now()
            ))
        }
        return persist()
    }

    private func handleDeleteLearnedItem(key: String) -> CommandResult {
        let descriptor = FetchDescriptor<Preference>()
        guard let all = try? modelContext.fetch(descriptor),
              let pref = all.first(where: { $0.key == key }) else {
            return .failure(.validationFailed(reason: "Präferenz nicht gefunden: \(key)"))
        }
        modelContext.delete(pref)
        return persist()
    }

    private func handleRememberNotes(_ notes: [MemoryNote]) -> CommandResult {
        for note in notes {
            guard let data = try? JSONEncoder().encode(note) else {
                modelContext.rollback()
                return .failure(.validationFailed(reason: "Notiz konnte nicht gespeichert werden."))
            }
            modelContext.insert(Preference(key: note.key, value: String(decoding: data, as: UTF8.self),
                                           scope: .global, source: .explicit, confirmedAt: note.date))
        }
        // Keep the newest notes only; old check-ins stop being useful.
        // What the user dictated stays until the user deletes it.
        let stored = fetchAll(Preference.self).compactMap { p in MemoryNote(p).flatMap { $0.kind == .fact ? nil : (p, $0.date) } }
        for (pref, _) in stored.sorted(by: { $0.1 > $1.1 }).dropFirst(MemoryNote.limit) { modelContext.delete(pref) }
        return persist()
    }

    // MARK: - Context Mode Handlers

    private func handleActivateContextMode(name: String, until: Date?) -> CommandResult {
        let allModes = (try? modelContext.fetch(FetchDescriptor<ContextMode>())) ?? []
        for mode in allModes { mode.isActive = false }
        if let match = allModes.first(where: { $0.name.lowercased() == name.lowercased() }) {
            match.isActive = true
            match.startDate = now()
            match.endDate = until
        } else {
            modelContext.insert(ContextMode(name: name, isActive: true, startDate: now(), endDate: until))
        }
        return persist()
    }

    private func handleDeactivateContextMode() -> CommandResult {
        let allModes = (try? modelContext.fetch(FetchDescriptor<ContextMode>())) ?? []
        for mode in allModes { mode.isActive = false }
        return persist()
    }

    // MARK: - Chat Handler

    private func handlePostUserMessage(content: String, isLocalOnly: Bool) -> CommandResult {
        let message = ChatMessage(role: .user, content: content, timestamp: now(), isLocalOnly: isLocalOnly)
        modelContext.insert(message)
        return persist()
    }

    private func handlePostAssistantMessage(content: String, outputType: AIOutputType, isBriefing: Bool, isLocalOnly: Bool, actionsJSON: String?, tab: String?) -> CommandResult {
        let message = ChatMessage(role: .assistant, content: content, outputType: outputType, timestamp: now(), isRead: tab != nil, isBriefing: isBriefing,
                                  isLocalOnly: isLocalOnly || tab != nil || ExternalCalendars.shared.isQuoted(in: content))
        message.actionsJSON = actionsJSON
        message.tabRaw = tab
        modelContext.insert(message)
        return persist()
    }

    private func handleMarkAssistantMessagesRead() -> CommandResult {
        let all = (try? modelContext.fetch(FetchDescriptor<ChatMessage>())) ?? []
        let unread = all.filter { $0.role == .assistant && !$0.isRead }
        guard !unread.isEmpty else { return .success() }
        for msg in unread { msg.isRead = true }
        return persist()
    }

    private func handleClearChatHistory() -> CommandResult {
        let all = (try? modelContext.fetch(FetchDescriptor<ChatMessage>())) ?? []
        for message in all { modelContext.delete(message) }
        return persist()
    }

    private func handleDismissBriefing(id: UUID) -> CommandResult {
        guard let all = try? modelContext.fetch(FetchDescriptor<ChatMessage>()),
              let message = all.first(where: { $0.id == id }) else {
            return .failure(.notFound(id: id))
        }
        message.isBriefingDismissed = true
        return persist()
    }

    // MARK: - Backup

    private func handleImportBackup(_ backup: DONNABackup, replace: Bool) -> CommandResult {
        do {
            try undoManager.importBackup(backup, replace: replace, context: modelContext)
        } catch {
            modelContext.rollback()
            return .failure(.validationFailed(reason: "Die Sicherung konnte nicht eingelesen werden."))
        }
        let result = persist()
        if case .success = result {
            NotificationScheduler.shared.rescheduleAll(modelContext: modelContext)
            WidgetBridge.refresh(modelContext: modelContext)
        }
        return result
    }

    // MARK: - Undo

    private func handleUndo() -> CommandResult {
        guard undoManager.canUndo else {
            return .failure(.undoUnavailable)
        }
        do {
            try undoManager.undo(context: modelContext)
            for routine in fetchAll(Routine.self) where routine.kind == .due { settleDue(routine) }
            let result = persist()
            NotificationScheduler.shared.rescheduleAll(modelContext: modelContext)
            WidgetBridge.refresh(modelContext: modelContext)
            return result
        } catch {
            return .failure(.validationFailed(reason: error.localizedDescription))
        }
    }
}

extension DONNACommand {
    var isNewEvent: Bool { if case .createEvent = self { true } else { false } }
}
