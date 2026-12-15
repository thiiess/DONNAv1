import SwiftUI
import SwiftData

/// Creates a routine, or edits the given one.
struct RoutineEditorSheet: View {
    private enum Rhythm: String, CaseIterable {
        case daily = "Täglich", weekdays = "Mo–Fr", custom = "Bestimmte Tage"
    }

    let routine: Routine?

    @Environment(\.modelContext) private var modelContext
    @State private var title: String
    @State private var category: RoutineCategory
    @State private var rhythm: Rhythm
    @State private var days: Set<Int>
    @State private var hasTime: Bool
    @State private var time: Date
    @State private var minutes: Int

    init(routine: Routine? = nil) {
        self.routine = routine
        let cal = Calendar.current
        _title    = State(initialValue: routine?.title ?? "")
        _category = State(initialValue: routine?.category ?? .custom)
        _hasTime  = State(initialValue: routine.map { $0.preferredTimeOfDay != nil } ?? true)
        _time     = State(initialValue: routine?.preferredTimeOfDay
            ?? cal.date(bySettingHour: 18, minute: 0, second: 0, of: .now) ?? .now)
        _minutes  = State(initialValue: routine?.durationMinutes ?? 30)
        switch routine?.frequency {
        case .weekdays: _rhythm = State(initialValue: .weekdays)
        case .weekly, .custom: _rhythm = State(initialValue: .custom)
        default: _rhythm = State(initialValue: .daily)
        }
        // „Weekly" routines (chat, check-in) run on the weekday they were created.
        let current: [Int] = switch routine?.frequency {
        case .weekly: [cal.component(.weekday, from: routine?.createdAt ?? .now)]
        case .custom: routine?.weekdays ?? []
        default: [cal.component(.weekday, from: .now)]
        }
        _days = State(initialValue: Set(current))
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        EditorSheet(
            title: routine == nil ? "Neue Routine" : "Routine bearbeiten",
            saveLabel: routine == nil ? "Hinzufügen" : "Speichern",
            canSave: !trimmedTitle.isEmpty && (rhythm != .custom || !days.isEmpty),
            onSave: save
        ) {
            EditorTitleField(prompt: "Wie heißt die Routine?", text: $title)

            section("Wann") {
                HStack(spacing: 8) {
                    ForEach(Rhythm.allCases, id: \.self) { r in
                        ChoiceChip(label: r.rawValue, isOn: rhythm == r) { withAnimation(DS.animation) { rhythm = r } }
                    }
                }
                if rhythm == .custom {
                    HStack(spacing: 6) {
                        ForEach(Routine.weekdayOrder, id: \.self) { day in
                            dayButton(day)
                        }
                    }
                }
                Toggle("Feste Uhrzeit", isOn: $hasTime.animation())
                if hasTime {
                    DatePicker("Uhrzeit", selection: $time, displayedComponents: .hourAndMinute)
                }
                Text(hasTime ? "Erinnerung 15 Minuten vorher." : "Ohne Uhrzeit gibt es keine Erinnerung.")
                    .font(.caption)
                    .foregroundStyle(DS.Colors.textTertiary)
            }

            section("Dauer") {
                Stepper("\(minutes) Minuten", value: $minutes, in: 5...480, step: 5)
            }

            section("Bereich") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach([RoutineCategory.sport, .learning, .nutrition, .skincare, .sleep, .custom], id: \.self) { c in
                        ChoiceChip(label: c.label, isOn: category == c) { category = c }
                    }
                }
            }
        }
        .tint(DS.Colors.warmAccent)
        .foregroundStyle(DS.Colors.textPrimary)
    }

    private func section(_ name: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(name).font(.caption).foregroundStyle(DS.Colors.textTertiary)
            content()
        }
    }

    private func dayButton(_ day: Int) -> some View {
        let isOn = days.contains(day)
        return Button {
            if isOn { days.remove(day) } else { days.insert(day) }
        } label: {
            Text(Routine.weekdayShort[day] ?? "")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isOn ? DS.Colors.onAccent : DS.Colors.warmAccent)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(isOn ? DS.Colors.warmAccent : DS.Colors.warmAccent.opacity(0.15), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func save() {
        guard !trimmedTitle.isEmpty else { return }
        let frequency: RoutineFrequency = switch rhythm {
        case .daily: .daily
        case .weekdays: .weekdays
        case .custom: .custom
        }
        let chosen = rhythm == .custom ? Array(days) : []
        let handler = CommandHandler(modelContext: modelContext)
        if let routine {
            _ = handler.execute(.updateRoutine(id: routine.id, title: trimmedTitle, frequency: frequency,
                                               preferredTimeOfDay: hasTime ? time : nil, durationMinutes: minutes,
                                               category: category, weekdays: chosen))
        } else {
            _ = handler.execute(.createRoutine(definition: RoutineDefinition(
                title: trimmedTitle, frequency: frequency, preferredTimeOfDay: hasTime ? time : nil,
                durationMinutes: minutes, category: category, weekdays: chosen)))
        }
    }
}
