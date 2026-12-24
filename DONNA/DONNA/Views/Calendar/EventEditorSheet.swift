import SwiftUI
import SwiftData

/// Creates an event, or edits the given one. Same frame and order as the editors for
/// tasks and routines.
struct EventEditorSheet: View {
    private enum Repeat: Hashable {
        case never, series(EventRecurrence), yearly

        var label: String {
            switch self {
            case .never: return "Nie"
            case .series(.weekly): return "Wöchentlich"
            case .series(.biweekly): return "Alle 2 Wochen"
            case .yearly: return "Jährlich"
            }
        }
    }

    let event: CalendarEvent?

    @Environment(\.modelContext) private var modelContext
    @Query private var allEvents: [CalendarEvent]
    @Query private var sleepWindows: [SleepWindow]

    @State private var title: String
    @State private var notes: String
    @State private var place: String
    @State private var day: Date
    /// Last day of a whole-day entry.
    @State private var lastDay: Date
    @State private var start: Date
    @State private var end: Date
    @State private var isAllDay: Bool
    @State private var isLocked: Bool
    @State private var rhythm: Repeat
    @State private var prepMinutes: Int
    @State private var showsMore: Bool

    /// `initialDate` anchors a new event to the day on screen, at the next full hour.
    init(event: CalendarEvent? = nil, initialDate: Date = .now) {
        self.event = event
        let cal = Calendar.current
        let start = event?.startTime ?? .suggestedStart(on: initialDate)
        _title = State(initialValue: event?.title ?? "")
        _notes = State(initialValue: event?.notes ?? "")
        _place = State(initialValue: event?.location ?? "")
        _day = State(initialValue: start)
        _lastDay = State(initialValue: event?.isMultiDay == true ? event!.endTime : start)
        _isLocked = State(initialValue: event?.isLocked ?? false)
        _rhythm = State(initialValue: event?.isAnnual == true ? .yearly : .never)
        _prepMinutes = State(initialValue: event?.prepTimeMinutes ?? 0)
        // Editing: what differs from the default is visible right away.
        _showsMore = State(initialValue: event.map { e in
            !(e.location ?? "").isEmpty || !(e.notes ?? "").isEmpty || (e.prepTimeMinutes ?? 0) > 0
                || e.isAnnual || e.seriesID != nil || e.isLocked
        } ?? false)
        let wholeDay = event.map { $0.isAnnual || $0.spansWholeDay } ?? false
        _isAllDay = State(initialValue: wholeDay)
        // A whole-day entry gets a sensible time, in case it is given one now.
        let shownStart = wholeDay ? cal.date(bySettingHour: 10, minute: 0, second: 0, of: start) ?? start : start
        _start = State(initialValue: shownStart)
        _end = State(initialValue: wholeDay || event == nil ? shownStart.addingTimeInterval(3600) : event!.endTime)
    }

    private var isYearly: Bool { rhythm == .yearly }
    private var isSeries: Bool { if case .series = rhythm { true } else { false } }
    private var wholeDay: Bool { isAllDay || isYearly }
    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var times: (start: Date, end: Date) {
        let cal = Calendar.current
        if wholeDay {
            return (cal.startOfDay(for: day), CalendarEvent.endOfDay(isYearly ? day : max(day, lastDay)))
        }
        func onDay(_ time: Date) -> Date {
            let c = cal.dateComponents([.hour, .minute], from: time)
            return cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: day) ?? time
        }
        let from = onDay(start), to = onDay(end)
        // „22:00 bis 2:00" ends the next day.
        return (from, to < from ? cal.date(byAdding: .day, value: 1, to: to) ?? to : to)
    }

    private var conflict: ConflictResult {
        guard !wholeDay else { return .none }
        return ConflictDetector().checkTimedEvent(start: times.start, end: times.end, against: allEvents + ExternalCalendars.shared.events,
                                                  sleepWindows: sleepWindows, excludingEventId: event?.id)
    }

    private var canSave: Bool {
        let daysAreValid = !isAllDay || isYearly || Calendar.current.startOfDay(for: lastDay) >= Calendar.current.startOfDay(for: day)
        return daysAreValid && !trimmedTitle.isEmpty && times.end > times.start
    }

    /// Sleep hours are the user's own rule, so the user may break it, but not by accident.
    /// Asked about a new time only, not again when just the title of a party changes.
    private var isInSleepHours: Bool {
        let isNewTime = event.map { $0.startTime != times.start || $0.endTime != times.end } ?? true
        return isNewTime && conflict.blockReason != nil
    }

    private var saveQuestion: String {
        let sleep = isInSleepHours ? (conflict.blockReason ?? "") + " " : ""
        return sleep + (isEditingSeries ? "Für welche Termine der Serie?" : "Trotzdem eintragen?")
    }
    private var isEditingSeries: Bool { event?.seriesID != nil && !wholeDay }

    private var saveChoices: [EditorChoice] {
        if isEditingSeries {
            return [
                EditorChoice("Nur diesen Termin") { save() },
                EditorChoice("Diesen und alle folgenden") { save(wholeSeries: true) },
            ]
        }
        return isInSleepHours ? [EditorChoice("Trotzdem eintragen") { save() }] : []
    }

    private var deleteActions: [EditorChoice] {
        guard let event else { return [] }
        let handler = CommandHandler(modelContext: modelContext)
        guard let seriesID = event.seriesID else {
            return [EditorChoice("Löschen") { _ = handler.execute(.deleteEvent(id: event.id)) }]
        }
        return [
            EditorChoice("Nur diesen Termin") { _ = handler.execute(.deleteEvent(id: event.id)) },
            EditorChoice("Diesen und alle folgenden") { _ = handler.execute(.deleteEventSeries(seriesID: seriesID, from: event.startTime)) },
        ]
    }

    var body: some View {
        EditorSheet(
            title: event == nil ? "Neuer Termin" : "Termin bearbeiten",
            saveLabel: event == nil ? "Hinzufügen" : "Speichern",
            canSave: canSave,
            onSave: { save() },
            deleteLabel: event == nil ? nil : "Termin löschen",
            deleteQuestion: event?.isLocked == true && event?.isAnnual == false ? "Fester Termin. Trotzdem löschen?" : nil,
            deleteActions: deleteActions,
            saveQuestion: saveQuestion,
            saveChoices: saveChoices,
            subject: event.map { ChatSubject(kind: .event, id: $0.id, title: $0.title) }
        ) {
            EditorTitleField(prompt: "Was steht an?", text: $title)

            EditorSection("Wann") {
                DatePicker(isAllDay && !isYearly ? "Erster Tag" : "Tag", selection: $day, displayedComponents: .date)
                    .onChange(of: day) { old, new in
                        // Moving the first day keeps the number of days.
                        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: old), to: Calendar.current.startOfDay(for: new)).day ?? 0
                        lastDay = max(new, Calendar.current.date(byAdding: .day, value: days, to: lastDay) ?? new)
                    }
                if isAllDay && !isYearly {
                    DatePicker("Letzter Tag", selection: $lastDay, displayedComponents: .date)
                    if Calendar.current.startOfDay(for: lastDay) < Calendar.current.startOfDay(for: day) {
                        ConflictWarningBanner(message: "Der letzte Tag liegt vor dem ersten.", isBlocking: true, icon: "calendar.badge.exclamationmark")
                    }
                }
                Toggle("Ganztägig", isOn: Binding(get: { wholeDay }, set: {
                    isAllDay = $0
                    if $0, case .series = rhythm { rhythm = .never }
                }).animation())
                    .disabled(isYearly)
                if !wholeDay {
                    DatePicker("Von", selection: $start, displayedComponents: .hourAndMinute)
                        .onChange(of: start) { old, new in
                            // Moving the start keeps the length.
                            end = end.addingTimeInterval(new.timeIntervalSince(old))
                        }
                    DatePicker("Bis", selection: $end, displayedComponents: .hourAndMinute)
                }
                if !wholeDay && times.end <= times.start {
                    ConflictWarningBanner(message: "Anfang und Ende sind gleich.", isBlocking: true, icon: "clock.badge.exclamationmark")
                } else {
                    if !wholeDay && !Calendar.current.isDate(times.start, inSameDayAs: times.end) {
                        Text("Endet am \(times.end.formatted(Date.FormatStyle(locale: Locale(identifier: "de_DE")).weekday(.wide).day().month(.wide))).")
                            .font(.caption)
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    if let reason = conflict.blockReason {
                        ConflictWarningBanner(message: reason, isBlocking: false, icon: "moon.zzz")
                    }
                }
                if let warning = conflict.overlapWarning {
                    ConflictWarningBanner(message: warning, isBlocking: false)
                }
            }

            EditorMoreOptions(summary: moreSummary, isOpen: $showsMore) {
            PlaceField(place: $place)

            EditorSection("Wiederholen") {
                if event?.seriesID != nil {
                    Text("\(event?.recurrence == nil ? "Teil einer beendeten Serie" : "Serie, " + event!.recurrence!.label). Beim Speichern wählst du, ob es für alle folgenden gilt.")
                        .font(.callout)
                        .foregroundStyle(DS.Colors.textSecondary)
                } else {
                    ChipRow(options: rhythms, label: \.label, selection: $rhythm)
                }
            }

            if !wholeDay && !isSeries {
                EditorSection("Vorbereitung davor") {
                    ChipRow(options: prepOptions, label: { $0 == 0 ? "Keine" : "\($0) Min" }, selection: $prepMinutes)
                }
            }

            if !isYearly {
                Toggle("Fester Termin, nicht verschieben", isOn: $isLocked)
            }

            EditorNotesField(text: $notes)
            }
        }
    }

    /// What „Mehr Optionen" holds, in plain words: „Ohne Ort, einmalig, ohne Vorbereitung".
    private var moreSummary: String {
        let typed = place.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = [typed.isEmpty ? "Ohne Ort" : typed]
        switch rhythm {
        case .never: parts.append(event?.seriesID != nil ? "Teil einer Serie" : "einmalig")
        case .series(let recurrence): parts.append(recurrence.label.lowercased())
        case .yearly: parts.append("jedes Jahr")
        }
        if !wholeDay && !isSeries { parts.append(prepMinutes == 0 ? "ohne Vorbereitung" : "\(prepMinutes) Minuten Vorbereitung") }
        if isLocked && !isYearly { parts.append("fest") }
        if !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append("mit Notiz") }
        return parts.joined(separator: ", ")
    }

    /// Whole-day events cannot be a series.
    private var rhythms: [Repeat] {
        !isAllDay ? [.never, .series(.weekly), .series(.biweekly), .yearly] : [.never, .yearly]
    }
    private var prepOptions: [Int] { Array(Set([0, 15, 30, 60, prepMinutes])).sorted() }

    private func save(wholeSeries: Bool = false) {
        guard canSave else { return }
        let handler = CommandHandler(modelContext: modelContext)
        let text = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let typed = place.trimmingCharacters(in: .whitespacesAndNewlines)
        let location = typed.isEmpty ? nil : typed
        let (from, to) = times
        let prep = wholeDay || prepMinutes == 0 ? nil : prepMinutes
        if let event {
            var changes = EventChanges()
            changes.title = .set(trimmedTitle)
            changes.startTime = .set(from)
            changes.endTime = .set(to)
            changes.isLocked = .set(isLocked || isYearly)
            changes.isAnnual = .set(isYearly)
            changes.prepTimeMinutes = prep.map { .set($0) } ?? .clear
            changes.notes = text.isEmpty ? .clear : .set(text)
            changes.location = location.map { .set($0) } ?? .clear
            changes.allowsSleepHours = true
            if case .series(let recurrence) = rhythm {
                _ = handler.execute(.repeatEvent(id: event.id, changes: changes, recurrence: recurrence))
                return
            }
            _ = handler.execute(wholeSeries ? .updateEventSeries(from: event.id, changes: changes) : .updateEvent(id: event.id, changes: changes))
        } else if case .series(let recurrence) = rhythm {
            _ = handler.execute(.createEventSeries(title: trimmedTitle, start: from, end: to, locked: isLocked,
                                                   notes: text.isEmpty ? nil : text, recurrence: recurrence, allowsSleepHours: true, location: location))
        } else {
            _ = handler.execute(.createEvent(title: trimmedTitle, start: from, end: to, locked: isLocked || isYearly,
                                             notes: text.isEmpty ? nil : text, isAnnual: isYearly, prepMinutes: prep, allowsSleepHours: true, location: location))
        }
    }
}
