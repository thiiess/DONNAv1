import SwiftUI
import SwiftData

/// Creates a routine, or edits the given one.
struct RoutineEditorSheet: View {
    private enum Rhythm: String, CaseIterable {
        // „Mo–Fr" is „Bestimmte Tage" with those days ticked (R3-24).
        case daily = "Täglich", custom = "Bestimmte Tage", everyOther = "Jeden 2. Tag"
    }
    private enum Timing: String, CaseIterable {
        case fixed = "Uhrzeit", flexible = "Am Vortag fragen", none = "Ohne Uhrzeit"
    }
    static let workdays: Set<Int> = [2, 3, 4, 5, 6]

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
    /// The user picked the area; the title no longer does.
    @State private var categoryChosen: Bool
    @State private var showsMore: Bool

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
        _categoryChosen = State(initialValue: routine != nil)
        // Editing: what differs from the default is visible right away.
        _showsMore = State(initialValue: routine.map { r in
            r.kind != .suggested(for: r.title) || r.durationMinutes != (r.kind == .build ? 30 : 5)
                || r.category != DayAdvisor.category(of: r.title) || !r.extraTimes.isEmpty
        } ?? false)
        if let routine, routine.kind == .due, let open = routine.occurrences.filter({ $0.status == .scheduled }).map(\.scheduledDate).min() { _start = State(initialValue: open) }
        switch routine?.frequency {
        case .weekdays: _rhythm = State(initialValue: .custom)
        case .custom where (routine?.intervalDays ?? 0) > 1: _rhythm = State(initialValue: .everyOther)
        case .weekly, .custom: _rhythm = State(initialValue: .custom)
        default: _rhythm = State(initialValue: .daily)
        }
        // „Weekly" routines (chat, check-in) run on the weekday they were created.
        let current: [Int] = switch routine?.frequency {
        case .weekdays: Array(Self.workdays)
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
                    // Kind and area follow the name until the user picks them („Kreatin" = Muss sein).
                    withAnimation(DS.animation) {
                        if !kindChosen { kind = .suggested(for: new) }
                        if !categoryChosen { category = DayAdvisor.category(of: new) }
                    }
                }

            EditorSection("Wie oft") {
                if kind == .due {
                    StepperRow(label: "Alle \(interval) Tage", value: $interval, range: 2...365, step: 1)
                    ChipRow(options: [3, 7, 14, 30], label: { $0 == 7 ? "1 Woche" : $0 == 14 ? "2 Wochen" : $0 == 30 ? "1 Monat" : "\($0) Tage" }, selection: $interval)
                    DatePicker("Nächstes Mal", selection: $start, displayedComponents: .date)
                } else {
                    ChipRow(options: Rhythm.allCases, label: \.rawValue, selection: Binding(get: { rhythm }, set: { new in
                        // A new routine starts with the working days ticked.
                        if new == .custom, rhythm != .custom, routine == nil { days = Self.workdays }
                        rhythm = new
                    }))
                    if rhythm == .custom {
                        HStack(spacing: 6) {
                            ForEach(Routine.weekdayOrder, id: \.self) { day in
                                dayButton(day)
                            }
                        }
                    }
                    if rhythm == .everyOther { DatePicker("Ab", selection: $start, displayedComponents: .date) }
                }
            }

            EditorSection("Wann") {
                ChipRow(options: timingOptions, label: \.rawValue, selection: $timing.animation())
                if hasTime {
                    DatePicker("Um", selection: $time, displayedComponents: .hourAndMinute)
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

            EditorMoreOptions(summary: moreSummary, isOpen: $showsMore) {
                EditorSection("Art") {
                    ChipRow(options: RoutineKind.allCases, label: \.title, selection: Binding(get: { kind }, set: { kind = $0; kindChosen = true }))
                    Text(kind.explanation).font(.caption).foregroundStyle(DS.Colors.textTertiary)
                }

                if kind == .build {
                    EditorSection("Dauer") {
                        StepperRow(label: "\(minutes) Minuten", value: $minutes, range: 5...480, step: 5)
                    }
                }

                if hasTime && kind != .due {
                    EditorSection("Mehrmals am Tag") {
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
                }

                EditorSection("Bereich") {
                    ChipRow(options: [RoutineCategory.sport, .learning, .nutrition, .skincare, .sleep, .custom], label: \.label,
                            selection: Binding(get: { category }, set: { category = $0; categoryChosen = true }))
                }
            }
            .onChange(of: kind) { _, new in kindChanged(to: new) }
        }
    }

    /// „Ohne Uhrzeit" is part of „Am Vortag fragen" for routines that may fall out; it stays
    /// for the other kinds and for a routine that has no time already, so none is lost.
    private var timingOptions: [Timing] {
        guard kind == .build else { return [.fixed, .none] }
        let hadNone = routine.map { !$0.isFlexible && $0.preferredTimeOfDay == nil } ?? false
        return hadNone ? Timing.allCases : [.fixed, .flexible]
    }

    /// What „Mehr Optionen" holds, in plain words.
    private var moreSummary: String {
        var parts = [kind.title]
        if kind == .build { parts.append("\(minutes) Minuten") }
        if hasTime, kind != .due, !extras.isEmpty { parts.append("\(extras.count + 1)-mal am Tag") }
        parts.append("Bereich \(category.label)")
        return parts.joined(separator: ", ")
    }

    private func dayButton(_ day: Int) -> some View {
        let isOn = days.contains(day)
        return Button {
            if isOn { days.remove(day) } else { days.insert(day) }
        } label: {
            Text(Routine.weekdayShort[day] ?? "")
                .font(.subheadline.weight(.medium))
                // Seven circles in one row: two letters must stay whole at the largest text.
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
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
        if !timingOptions.contains(timing) { timing = .fixed }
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
        case .custom where days == Self.workdays: .weekdays
        case .custom, .everyOther: .custom
        }
        let interval = isDue ? interval : rhythm == .everyOther ? max(2, routine?.intervalDays ?? 2) : 0
        let chosen = !isDue && rhythm == .custom && frequency == .custom ? Array(days) : []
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
