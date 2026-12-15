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

    init(task: DONNATask? = nil) {
        self.task = task
        let cal = Calendar.current
        let nextHour = cal.date(bySetting: .minute, value: 0, of: Date().addingTimeInterval(3600)) ?? Date()
        _title    = State(initialValue: task?.title ?? "")
        _notes    = State(initialValue: task?.notes ?? "")
        _hasDate  = State(initialValue: task?.dueDate != nil)
        _hasTime  = State(initialValue: task?.dueTimeIncluded ?? false)
        _priority = State(initialValue: task?.priority ?? .none)
        if let date = task?.dueDate {
            // A date-only task gets a sensible time, in case one is added now.
            _due = State(initialValue: task?.dueTimeIncluded == true
                ? date
                : cal.date(bySettingHour: 18, minute: 0, second: 0, of: date) ?? date)
        } else {
            _due = State(initialValue: nextHour)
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
            onDelete: {
                if let task { _ = CommandHandler(modelContext: modelContext).execute(.deleteTask(id: task.id)) }
            },
            subject: task.map { ChatSubject(kind: .task, id: $0.id, title: $0.title) }
        ) {
            EditorTitleField(prompt: "Was ist zu tun?", text: $title)
            dateSection
            prioritySection
            TextField("Notizen", text: $notes, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(3...8)
                .foregroundStyle(DS.Colors.textPrimary)
        }
    }

    private var dateSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ChoiceChip(label: "Kein Datum", isOn: !hasDate) { withAnimation(DS.animation) { hasDate = false; hasTime = false } }
                ChoiceChip(label: "Heute", isOn: isDay(0)) { pickDay(0) }
                ChoiceChip(label: "Morgen", isOn: isDay(1)) { pickDay(1) }
            }
            if hasDate {
                DatePicker("Fällig am", selection: $due, displayedComponents: .date)
                Toggle("Uhrzeit", isOn: $hasTime.animation())
                if hasTime {
                    DatePicker("Fällig um", selection: $due, displayedComponents: .hourAndMinute)
                }
                Text(hasTime ? "Erinnerung 30 Minuten vorher." : "Erinnerung am Morgen des Tages.")
                    .font(.caption)
                    .foregroundStyle(DS.Colors.textTertiary)
            }
        }
        .tint(DS.Colors.warmAccent)
        .foregroundStyle(DS.Colors.textPrimary)
    }

    private var prioritySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Priorität").font(.caption).foregroundStyle(DS.Colors.textTertiary)
            HStack(spacing: 8) {
                ForEach(Priority.allCases, id: \.self) { p in
                    ChoiceChip(label: p.label, isOn: priority == p) { priority = p }
                }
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
            due = cal.date(bySettingHour: time.hour ?? 18, minute: time.minute ?? 0, second: 0, of: day) ?? day
        }
    }

    private func save() {
        guard !trimmedTitle.isEmpty else { return }
        let text = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let date = hasDate ? (hasTime ? due : Calendar.current.startOfDay(for: due)) : nil
        let handler = CommandHandler(modelContext: modelContext)
        guard let task else {
            _ = handler.execute(.createTask(title: trimmedTitle, dueDate: date, priority: priority,
                                            notes: text.isEmpty ? nil : text, dueTimeIncluded: hasTime))
            return
        }
        var changes = TaskChanges()
        changes.title = .set(trimmedTitle)
        changes.notes = text.isEmpty ? .clear : .set(text)
        changes.dueDate = date.map { .set($0) } ?? .clear
        changes.dueTimeIncluded = .set(hasDate && hasTime)
        changes.priority = .set(priority)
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
