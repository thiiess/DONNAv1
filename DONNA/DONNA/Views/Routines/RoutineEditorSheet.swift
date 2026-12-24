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
    @State private var kind: RoutineKind
    /// The user picked the kind; the title no longer does.
    @State private var kindChosen: Bool
    @State private var interval: Int
    @State private var extras: [Date]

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
        _kind = State(initialValue: routine?.kind ?? .build)
        _kindChosen = State(initialValue: routine != nil)
        _interval = State(initialValue: routine.map { $0.intervalDays > 1 ? $0.intervalDays : 7 } ?? 7)
        _extras = State(initialValue: (routine?.extraTimes ?? []).compactMap { cal.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: .now) })
        if let routine, routine.kind == .due, let open = routine.occurrences.filter({ $0.status == .scheduled }).map(\.scheduledDate).min() { _start = State(initialValue: open) }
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
            canSave: !trimmedTitle.isEmpty && (kind == .due || rhythm != .custom || !days.isEmpty),
            onSave: save
        ) {
            EditorTitleField(prompt: "Wie heißt die Routine?", text: $title)

                .onChange(of: title) { _, new in
                    if !kindChosen { withAnimation(DS.animation) { kind = .suggested(for: new) } }
                }

            EditorSection("Art") {
                ChipRow(options: RoutineKind.allCases, label: \.title, selection: Binding(get: { kind }, set: { kind = $0; kindChosen = true }))
                Text(kind.explanation).font(.caption).foregroundStyle(DS.Colors.textTertiary)
            }
            .onChange(of: kind) { _, new in kindChanged(to: new) }

            EditorSection("Wann") {
                if kind == .due {
                    StepperRow(label: "Alle \(interval) Tage", value: $interval, range: 2...365, step: 1)
                    ChipRow(options: [3, 7, 14, 30], label: { $0 == 7 ? "1 Woche" : $0 == 14 ? "2 Wochen" : $0 == 30 ? "1 Monat" : "\($0) Tage" }, selection: $interval)
                    DatePicker("Nächstes Mal", selection: $start, displayedComponents: .date)
                } else {
                ChipRow(options: Rhythm.allCases, label: \.rawValue, selection: $rhythm)
                if rhythm == .custom {
                    HStack(spacing: 6) {
                        ForEach(Routine.weekdayOrder, id: \.self) { day in
                            dayButton(day)
                        }
                    }
                }
                if rhythm == .everyOther { DatePicker("Ab", selection: $start, displayedComponents: .date) }
                }
                ChipRow(options: kind == .build ? Timing.allCases : [.fixed, .none], label: \.rawValue, selection: $timing.animation())
                if hasTime {
                    DatePicker("Um", selection: $time, displayedComponents: .hourAndMinute)
                    if kind != .due {
                        ForEach(extras.indices, id: \.self) { index in
                            HStack {
                                DatePicker("Und um", selection: Binding(get: { extras.indices.contains(index) ? extras[index] : .now }, set: { if extras.indices.contains(index) { extras[index] = $0 } }), displayedComponents: .hourAndMinute)
                                Button { extras.remove(at: index) } label: { Image(systemName: "minus.circle") }
                                    .buttonStyle(.plain).foregroundStyle(DS.Colors.textSecondary).accessibilityLabel("Uhrzeit entfernen")
                            }
                        }
                        if extras.count < 5 {
                            Button("Weitere Uhrzeit am selben Tag") { extras.append((extras.last ?? time).addingTimeInterval(4 * 3600)) }.buttonStyle(.donna(.secondary))
                        }
                    }
                } else if timing == .flexible {
                    ChipRow(options: [nil, .morning, .midday, .evening] as [DayPart?], label: { $0?.label.capitalized ?? "Egal wann" }, selection: $dayPart)
                }
                Text(kind == .due ? "Eine Erinnerung am Tag, bis es erledigt ist."
                     : kind == .must && hasTime ? "Pünktlich, nach 30 Minuten und nach 2 Stunden, solange es offen ist."
                     : hasTime ? "Erinnerung 15 Minuten vorher."
                     : timing == .flexible ? "Am Abend vorher schlägt DONNA freie Zeiten vor, die zu deinen Terminen passen."
                     : "Ohne Uhrzeit gibt es keine Erinnerung.")
                    .font(.caption)
                    .foregroundStyle(DS.Colors.textTertiary)
            }

            if kind == .build {
                EditorSection("Dauer") {
                    StepperRow(label: "\(minutes) Minuten", value: $minutes, range: 5...480, step: 5)
                }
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

    private func kindChanged(to kind: RoutineKind) {
        if kind != .build, timing == .flexible { timing = .fixed }
        guard routine == nil else { return }
        minutes = kind == .build ? 30 : 5
        if kind == .due { timing = .none }
        if kind == .must {
            timing = .fixed
            // Next to what is there already, so both come as one reminder.
            let others = ((try? modelContext.fetch(FetchDescriptor<Routine>())) ?? []).filter { $0.isActive && $0.kind == .must }.compactMap(\.preferredTimeOfDay)
            time = others.min { Self.minutes($0) < Self.minutes($1) } ?? Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: .now) ?? time
        }
    }

    private static func minutes(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private func save() {
        guard !trimmedTitle.isEmpty, routine?.isGone != true else { return }
        let isDue = kind == .due
        let more = hasTime && !isDue ? Set(extras.map(Self.minutes)).subtracting([Self.minutes(time)]).sorted() : []
        let frequency: RoutineFrequency = switch rhythm {
        case _ where isDue: .custom
        case .daily: .daily
        case .weekdays: .weekdays
        case .custom, .everyOther: .custom
        }
        let interval = isDue ? interval : rhythm == .everyOther ? max(2, routine?.intervalDays ?? 2) : 0
        let chosen = !isDue && rhythm == .custom ? Array(days) : []
        let first = isDue || rhythm == .everyOther ? start : nil
        let handler = CommandHandler(modelContext: modelContext)
        if let routine {
            _ = handler.execute(.updateRoutine(id: routine.id, title: trimmedTitle, frequency: frequency,
                                               preferredTimeOfDay: hasTime ? time : nil, durationMinutes: minutes,
                                               category: category, weekdays: chosen, isFlexible: timing == .flexible,
                                               dayPart: timing == .flexible ? dayPart : nil, intervalDays: interval, startDate: first, kind: kind, extraTimes: more))
        } else {
            _ = handler.execute(.createRoutine(definition: RoutineDefinition(
                title: trimmedTitle, frequency: frequency, preferredTimeOfDay: hasTime ? time : nil,
                durationMinutes: minutes, category: category, weekdays: chosen, isFlexible: timing == .flexible,
                dayPart: timing == .flexible ? dayPart : nil, intervalDays: interval, startDate: first, kind: kind, extraTimes: more)))
        }
    }
}
