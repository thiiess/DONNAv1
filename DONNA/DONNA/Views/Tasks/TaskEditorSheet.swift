import SwiftUI
import SwiftData

/// Creates a task, or edits the given one.
struct TaskEditorSheet: View {
    let task: DONNATask?

    @Environment(\.modelContext) private var modelContext
    @State private var title: String
    @State private var notes: String
    @State private var hasDate: Bool
    @State private var hasTime: Bool
    @State private var due: Date
    @State private var priority: Priority
    @State private var blockedBy: UUID?
    /// Set for „irgendwann bis due“.
    @State private var windowStart: Date?
    @State private var showsMore: Bool
    @Query private var allTasks: [DONNATask]
    @Query private var events: [CalendarEvent]

    init(task: DONNATask? = nil) {
        self.task = task
        let cal = Calendar.current
        _title    = State(initialValue: task?.title ?? "")
        _notes    = State(initialValue: task?.notes ?? "")
        _hasDate  = State(initialValue: task?.dueDate != nil)
        _hasTime  = State(initialValue: task?.dueTimeIncluded ?? false)
        _blockedBy = State(initialValue: task?.blockedByTaskId)
        _windowStart = State(initialValue: task?.dueDate == nil ? nil : task?.windowStart)
        _priority = State(initialValue: task?.priority ?? .none)
        // Editing: what differs from the default is visible right away.
        _showsMore = State(initialValue: task.map { $0.priority != .none || $0.blockedByTaskId != nil || !($0.notes ?? "").isEmpty } ?? false)
        if let date = task?.dueDate {
            // A date-only task gets a sensible time, in case one is added now.
            _due = State(initialValue: task?.dueTimeIncluded == true
                ? date
                : cal.date(bySettingHour: 18, minute: 0, second: 0, of: date) ?? date)
        } else {
            _due = State(initialValue: .suggestedStart())
        }
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        EditorSheet(
            title: task == nil ? "Neue Aufgabe" : "Aufgabe bearbeiten",
            saveLabel: task == nil ? "Hinzufügen" : "Speichern",
            canSave: !trimmedTitle.isEmpty,
            onSave: save,
            deleteLabel: task == nil ? nil : "Aufgabe löschen",
            deleteActions: task.map { task in
                [EditorChoice("Löschen") { _ = CommandHandler(modelContext: modelContext).execute(.deleteTask(id: task.id)) }]
            } ?? [],
            subject: task.map { ChatSubject(kind: .task, id: $0.id, title: $0.title) }
        ) {
            EditorTitleField(prompt: "Was ist zu tun?", text: $title)
            dateSection
            EditorMoreOptions(summary: moreSummary, isOpen: $showsMore) {
                prioritySection
                waitingSection
                EditorNotesField(text: $notes)
            }
        }
    }

    /// What „Mehr Optionen" holds, in plain words.
    private var moreSummary: String {
        var parts = [priority == .none ? "Ohne Priorität" : "Priorität \(priority.label.lowercased())"]
        if let blocker { parts.append("wartet auf „\(blocker.title)“") }
        if !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append("mit Notiz") }
        return parts.joined(separator: ", ")
    }

    private var dateSection: some View {
        EditorSection("Wann") {
            FlowLayout(spacing: 8) {
                ChoiceChip(label: "Kein Datum", isOn: !hasDate) { withAnimation(DS.animation) { hasDate = false; hasTime = false; windowStart = nil } }
                ChoiceChip(label: "Heute", isOn: isDay(0)) { pickDay(0) }
                ChoiceChip(label: "Morgen", isOn: isDay(1)) { pickDay(1) }
                ChoiceChip(label: "Diese Woche", isOn: isWindow(TaskWindow.thisWeek())) { pickWindow(TaskWindow.thisWeek()) }
                ChoiceChip(label: "Nächste Woche", isOn: isWindow(TaskWindow.nextWeek())) { pickWindow(TaskWindow.nextWeek()) }
            }
            if hasDate {
                DatePicker(windowStart == nil ? "Tag" : "Bis", selection: $due, in: (windowStart ?? .distantPast)..., displayedComponents: .date)
                Toggle("Irgendwann bis dahin", isOn: Binding(
                    get: { windowStart != nil },
                    set: { on in withAnimation(DS.animation) {
                        windowStart = on ? min(Calendar.current.startOfDay(for: .now), Calendar.current.startOfDay(for: due)) : nil
                        if on { hasTime = false }
                    } }))
                if windowStart == nil {
                    Toggle("Uhrzeit", isOn: $hasTime.animation())
                        .onChange(of: hasTime) { _, on in
                            // For another day, start with the hours in which things usually get done.
                            guard on, task?.dueTimeIncluded != true, !Calendar.current.isDateInToday(due) else { return }
                            due = Calendar.current.date(bySettingHour: FocusTime.startHour(modelContext: modelContext), minute: 0, second: 0, of: due) ?? due
                        }
                    if hasTime {
                        DatePicker("Um", selection: $due, displayedComponents: .hourAndMinute)
                    }
                }
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(DS.Colors.textTertiary)
            }
        }
    }

    private var caption: String {
        guard let windowStart else { return hasTime ? "Erinnerung 30 Minuten vorher." : "Erinnerung am Morgen des Tages." }
        let quiet = TaskWindow.quietDay(start: windowStart, end: due, from: .now, events: events)
        let tip = quiet.map { "Am ruhigsten ist \(TaskWindow.day($0)). " } ?? ""
        return tip + "DONNA nennt den Tag im Überblick und erinnert am letzten Tag."
    }

    private func isWindow(_ w: (start: Date, end: Date)) -> Bool {
        guard hasDate, let windowStart else { return false }
        let cal = Calendar.current
        return cal.isDate(due, inSameDayAs: w.end) && cal.isDate(windowStart, inSameDayAs: w.start)
    }

    private func pickWindow(_ w: (start: Date, end: Date)) {
        withAnimation(DS.animation) {
            hasDate = true; hasTime = false
            windowStart = w.start
            due = w.end
        }
    }

    private var prioritySection: some View {
        EditorSection("Priorität") {
            ChipRow(options: Priority.allCases, label: \.label, selection: $priority)
        }
    }

    private var possibleBlockers: [DONNATask] { DONNATask.possibleBlockers(for: task?.id, in: allTasks) }
    private var blocker: DONNATask? { possibleBlockers.first { $0.id == blockedBy } }

    @ViewBuilder
    private var waitingSection: some View {
        if !possibleBlockers.isEmpty {
            EditorSection("Wartet auf") {
                Picker("Erst erledigen", selection: Binding(get: { blocker?.id }, set: { blockedBy = $0 })) {
                    Text("Nichts").tag(UUID?.none)
                    ForEach(possibleBlockers) { Text($0.title).tag(Optional($0.id)) }
                }
                .pickerStyle(.menu)
                .tint(DS.Colors.warmAccent)
            }
        }
    }

    private func isDay(_ offset: Int) -> Bool {
        guard hasDate, let day = Calendar.current.date(byAdding: .day, value: offset, to: .now) else { return false }
        return Calendar.current.isDate(due, inSameDayAs: day)
    }

    private func pickDay(_ offset: Int) {
        let cal = Calendar.current
        guard let day = cal.date(byAdding: .day, value: offset, to: .now) else { return }
        let time = cal.dateComponents([.hour, .minute], from: due)
        withAnimation(DS.animation) {
            hasDate = true
            windowStart = nil
            due = cal.date(bySettingHour: time.hour ?? 18, minute: time.minute ?? 0, second: 0, of: day) ?? day
        }
    }

    private func save() {
        guard !trimmedTitle.isEmpty else { return }
        let text = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let window = hasDate ? windowStart : nil
        let date = hasDate ? (hasTime && window == nil ? due : Calendar.current.startOfDay(for: due)) : nil
        let handler = CommandHandler(modelContext: modelContext)
        guard let task else {
            _ = handler.execute(.createTask(title: trimmedTitle, dueDate: date, priority: priority,
                                            notes: text.isEmpty ? nil : text, dueTimeIncluded: hasTime && window == nil, blockedBy: blocker?.id, windowStart: window))
            return
        }
        var changes = TaskChanges()
        changes.title = .set(trimmedTitle)
        changes.notes = text.isEmpty ? .clear : .set(text)
        changes.dueDate = date.map { .set($0) } ?? .clear
        changes.dueTimeIncluded = .set(hasDate && hasTime && window == nil)
        changes.windowStart = window.map { .set($0) } ?? .clear
        changes.priority = .set(priority)
        changes.blockedBy = blocker.map { .set($0.id) } ?? .clear
        _ = handler.execute(.updateTask(id: task.id, changes: changes))
    }
}

extension Priority {
    var label: String {
        switch self {
        case .none: return "Keine"
        case .low: return "Niedrig"
        case .medium: return "Mittel"
        case .high: return "Hoch"
        }
    }
}
