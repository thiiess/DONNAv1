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
    @State private var day: Date
    @State private var start: Date
    @State private var end: Date
    @State private var isAllDay: Bool
    @State private var isLocked: Bool
    @State private var rhythm: Repeat
    @State private var prepMinutes: Int

    /// `initialDate` anchors a new event to the day on screen, at the next full hour.
    init(event: CalendarEvent? = nil, initialDate: Date = .now) {
        self.event = event
        let cal = Calendar.current
        let hour = min(cal.component(.hour, from: .now) + 1, 22)
        let start = event?.startTime ?? cal.date(bySettingHour: hour, minute: 0, second: 0, of: initialDate) ?? initialDate
        _title = State(initialValue: event?.title ?? "")
        _notes = State(initialValue: event?.notes ?? "")
        _day = State(initialValue: start)
        _isLocked = State(initialValue: event?.isLocked ?? false)
        _rhythm = State(initialValue: event?.isAnnual == true ? .yearly : .never)
        _prepMinutes = State(initialValue: event?.prepTimeMinutes ?? 0)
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
            return (cal.startOfDay(for: day), cal.date(bySettingHour: 23, minute: 59, second: 0, of: day) ?? day)
        }
        func onDay(_ time: Date) -> Date {
            let c = cal.dateComponents([.hour, .minute], from: time)
            return cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: day) ?? time
        }
        return (onDay(start), onDay(end))
    }

    private var conflict: ConflictResult {
        guard !wholeDay else { return .none }
        return ConflictDetector().checkTimedEvent(start: times.start, end: times.end, against: allEvents,
                                                  sleepWindows: sleepWindows, excludingEventId: event?.id)
    }

    private var canSave: Bool { !trimmedTitle.isEmpty && times.end > times.start && conflict.blockReason == nil }

    private var deleteActions: [EditorDelete] {
        guard let event else { return [] }
        let handler = CommandHandler(modelContext: modelContext)
        guard let seriesID = event.seriesID else {
            return [EditorDelete("Löschen") { _ = handler.execute(.deleteEvent(id: event.id)) }]
        }
        return [
            EditorDelete("Nur diesen Termin") { _ = handler.execute(.deleteEvent(id: event.id)) },
            EditorDelete("Diesen und alle folgenden") { _ = handler.execute(.deleteEventSeries(seriesID: seriesID, from: event.startTime)) },
        ]
    }

    var body: some View {
        EditorSheet(
            title: event == nil ? "Neuer Termin" : "Termin bearbeiten",
            saveLabel: event == nil ? "Hinzufügen" : "Speichern",
            canSave: canSave,
            onSave: save,
            deleteLabel: event == nil ? nil : "Termin löschen",
            deleteQuestion: event?.isLocked == true && event?.isAnnual == false ? "Fester Termin. Trotzdem löschen?" : nil,
            deleteActions: deleteActions,
            subject: event.map { ChatSubject(kind: .event, id: $0.id, title: $0.title) }
        ) {
            EditorTitleField(prompt: "Was steht an?", text: $title)

            EditorSection("Wann") {
                DatePicker("Tag", selection: $day, displayedComponents: .date)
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
                    ConflictWarningBanner(message: "Das Ende liegt vor dem Anfang. Ein Termin geht höchstens bis Mitternacht.", isBlocking: true, icon: "clock.badge.exclamationmark")
                } else if let reason = conflict.blockReason {
                    ConflictWarningBanner(message: reason, isBlocking: true)
                } else if let warning = conflict.overlapWarning {
                    ConflictWarningBanner(message: warning, isBlocking: false)
                }
            }

            EditorSection("Wiederholen") {
                if event?.seriesID != nil {
                    Text("Teil einer Serie. Änderungen gelten nur für diesen Termin.")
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

    /// Neither an existing single event nor a whole-day one can become a series yet.
    private var rhythms: [Repeat] {
        event == nil && !isAllDay ? [.never, .series(.weekly), .series(.biweekly), .yearly] : [.never, .yearly]
    }
    private var prepOptions: [Int] { Array(Set([0, 15, 30, 60, prepMinutes])).sorted() }

    private func save() {
        guard canSave else { return }
        let handler = CommandHandler(modelContext: modelContext)
        let text = notes.trimmingCharacters(in: .whitespacesAndNewlines)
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
            _ = handler.execute(.updateEvent(id: event.id, changes: changes))
        } else if case .series(let recurrence) = rhythm {
            _ = handler.execute(.createEventSeries(title: trimmedTitle, start: from, end: to, locked: isLocked,
                                                   notes: text.isEmpty ? nil : text, recurrence: recurrence))
        } else {
            _ = handler.execute(.createEvent(title: trimmedTitle, start: from, end: to, locked: isLocked || isYearly,
                                             notes: text.isEmpty ? nil : text, isAnnual: isYearly, prepMinutes: prep))
        }
    }
}
