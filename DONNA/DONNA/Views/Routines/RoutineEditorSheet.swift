import SwiftUI
import SwiftData

/// Creates a routine, or edits the given one.
struct RoutineEditorSheet: View {
    private enum Rhythm: String, CaseIterable {
        case daily = "Täglich", weekdays = "Mo–Fr", everyOther = "Jeden 2. Tag", custom = "Bestimmte Tage"
    }
    private enum Timing: String, CaseIterable {
        case fixed = "Feste Uhrzeit", flexible = "Am Vortag fragen", none = "Ohne Uhrzeit"
    }

    let routine: Routine?

    @Environment(\.modelContext) private var modelContext
    @State private var title: String
    @State private var category: RoutineCategory
    @State private var rhythm: Rhythm
    @State private var days: Set<Int>
    @State private var timing: Timing
    @State private var dayPart: DayPart?
    private var hasTime: Bool { timing == .fixed }
    @State private var time: Date
    @State private var minutes: Int
    @State private var start: Date

    init(routine: Routine? = nil) {
        self.routine = routine
        let cal = Calendar.current
        _title    = State(initialValue: routine?.title ?? "")
        _category = State(initialValue: routine?.category ?? .custom)
        _timing   = State(initialValue: routine.map { $0.isFlexible ? .flexible : $0.preferredTimeOfDay != nil ? .fixed : .none } ?? .fixed)
        _dayPart  = State(initialValue: routine?.dayPart)
        _time     = State(initialValue: routine?.preferredTimeOfDay
            ?? cal.date(bySettingHour: 18, minute: 0, second: 0, of: .now) ?? .now)
        _minutes  = State(initialValue: routine?.durationMinutes ?? 30)
        _start = State(initialValue: routine.map { ($0.intervalDays > 1 ? $0.intervalStart : nil) ?? RoutineScheduler.defaultStart(for: $0) } ?? cal.startOfDay(for: .now))
        switch routine?.frequency {
        case .weekdays: _rhythm = State(initialValue: .weekdays)
        case .custom where (routine?.intervalDays ?? 0) > 1: _rhythm = State(initialValue: .everyOther)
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

            EditorSection("Wann") {
                ChipRow(options: Rhythm.allCases, label: \.rawValue, selection: $rhythm)
                if rhythm == .custom {
                    HStack(spacing: 6) {
                        ForEach(Routine.weekdayOrder, id: \.self) { day in
                            dayButton(day)
                        }
                    }
                }
                if rhythm == .everyOther { DatePicker("Ab", selection: $start, displayedComponents: .date) }
                ChipRow(options: Timing.allCases, label: \.rawValue, selection: $timing.animation())
                if hasTime {
                    DatePicker("Um", selection: $time, displayedComponents: .hourAndMinute)
                } else if timing == .flexible {
                    ChipRow(options: [nil, .morning, .midday, .evening] as [DayPart?], label: { $0?.label.capitalized ?? "Egal wann" }, selection: $dayPart)
                }
                Text(hasTime ? "Erinnerung 15 Minuten vorher."
                     : timing == .flexible ? "Am Abend vorher schlägt DONNA freie Zeiten vor, die zu deinen Terminen passen."
                     : "Ohne Uhrzeit gibt es keine Erinnerung.")
                    .font(.caption)
                    .foregroundStyle(DS.Colors.textTertiary)
            }

            EditorSection("Dauer") {
                StepperRow(label: "\(minutes) Minuten", value: $minutes, range: 5...480, step: 5)
            }

            EditorSection("Bereich") {
                ChipRow(options: [RoutineCategory.sport, .learning, .nutrition, .skincare, .sleep, .custom], label: \.label, selection: $category)
            }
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
        case .custom, .everyOther: .custom
        }
        let interval = rhythm == .everyOther ? max(2, routine?.intervalDays ?? 2) : 0
        let chosen = rhythm == .custom ? Array(days) : []
        let handler = CommandHandler(modelContext: modelContext)
        if let routine {
            _ = handler.execute(.updateRoutine(id: routine.id, title: trimmedTitle, frequency: frequency,
                                               preferredTimeOfDay: hasTime ? time : nil, durationMinutes: minutes,
                                               category: category, weekdays: chosen, isFlexible: timing == .flexible,
                                               dayPart: timing == .flexible ? dayPart : nil, intervalDays: interval, startDate: rhythm == .everyOther ? start : nil))
        } else {
            _ = handler.execute(.createRoutine(definition: RoutineDefinition(
                title: trimmedTitle, frequency: frequency, preferredTimeOfDay: hasTime ? time : nil,
                durationMinutes: minutes, category: category, weekdays: chosen, isFlexible: timing == .flexible,
                dayPart: timing == .flexible ? dayPart : nil, intervalDays: interval, startDate: rhythm == .everyOther ? start : nil)))
        }
    }
}
