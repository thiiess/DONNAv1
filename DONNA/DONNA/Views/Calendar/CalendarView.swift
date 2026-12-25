import SwiftUI
import SwiftData

// MARK: - Calendar Mode

private enum CalendarMode: String, CaseIterable {
    case day   = "Tag"
    case week  = "Woche"
    case month = "Monat"
}

// MARK: - CalendarView

struct CalendarView: View {
    @State private var selectedDate: Date = .now
    @State private var calendarMode: CalendarMode = {
        #if DEBUG
        if TestEnvironment.isDemo, let mode = UserDefaults.standard.string(forKey: "donna_mode").flatMap(CalendarMode.init(rawValue:)) { return mode }
        #endif
        return .day
    }()
    @State private var showingCreationSheet = false

    /// Tag / Woche / Monat. On the iPhone the system's segments do not grow with the text (R3-20),
    /// so they are drawn here; the Mac keeps its own control.
    @ViewBuilder
    private var modePicker: some View {
        #if os(iOS)
        HStack(spacing: 2) {
            ForEach(CalendarMode.allCases, id: \.self) { mode in
                let isOn = mode == calendarMode
                Button { withAnimation(DS.animation) { calendarMode = mode } } label: {
                    Text(mode.rawValue)
                        .font(.subheadline.weight(isOn ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isOn ? DS.Colors.onAccent : DS.Colors.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(isOn ? DS.Colors.warmAccent : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(DS.Colors.backgroundSecondary, in: Capsule())
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        #else
        Picker("Ansicht", selection: $calendarMode) {
            ForEach(CalendarMode.allCases, id: \.self) { mode in
                Text(mode.rawValue).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        #endif
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                modePicker
                .padding(.horizontal, DS.Spacing.horizontal)
                .padding(.vertical, 8)
                .background(DS.Colors.appBackground)

                navHeader

                Rectangle()
                    .fill(DS.Colors.separator)
                    .frame(height: 1)

                HintCard(tab: .calendar) { day in
                    withAnimation(DS.animation) {
                        selectedDate = day
                        calendarMode = .day
                    }
                }
                if calendarMode == .day, Calendar.current.isDateInToday(selectedDate) { LearnBar() }

                switch calendarMode {
                case .day:
                    DayView(date: selectedDate)
                        .background(DS.Colors.appBackground)
                        #if os(iOS)
                        .simultaneousGesture(daySwipe)
                        #endif
                case .week:
                    WeekView(weekStart: weekStart) { day in
                        withAnimation(DS.animation) {
                            selectedDate = day
                            calendarMode = .day
                        }
                    }
                        .background(DS.Colors.appBackground)
                case .month:
                    MonthView(month: selectedDate) { day in
                        // Tapping a day opens it in the day view.
                        withAnimation(DS.animation) {
                            selectedDate = day
                            calendarMode = .day
                        }
                    }
                    .background(DS.Colors.appBackground)
                }
            }
            .background(DS.Colors.appBackground)
            .donnaTitle("Kalender")
            .toolbar {
                ToolbarItem(placement: Self.todayPlacement) {
                    Button("Heute") {
                        withAnimation(DS.animation) { selectedDate = .now }
                    }
                    .foregroundStyle(DS.Colors.warmAccent)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showingCreationSheet = true } label: { Label("Neuer Termin", systemImage: "plus") }
                        .tint(DS.Colors.warmAccent)
                }
            }
            .sheet(isPresented: $showingCreationSheet) {
                EventEditorSheet(initialDate: selectedDate)
            }
        }
    }

    #if os(iOS)
    private static let todayPlacement = ToolbarItemPlacement.topBarLeading

    /// Mostly horizontal and long enough, so scrolling the day never changes it.
    private var daySwipe: some Gesture {
        DragGesture(minimumDistance: 40).onEnded { value in
            guard abs(value.translation.width) > 80,
                  abs(value.translation.width) > 2 * abs(value.translation.height) else { return }
            withAnimation(DS.animation) { selectedDate = shift(by: value.translation.width < 0 ? 1 : -1) }
        }
    }
    #else
    private static let todayPlacement = ToolbarItemPlacement.primaryAction
    #endif

    // MARK: - Navigation Header

    private var navHeader: some View {
        HStack {
            Button {
                withAnimation(DS.animation) { selectedDate = shift(by: -1) }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title3)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .padding(8)
            }
            .buttonStyle(.plain)

            Spacer()

            Group {
            switch calendarMode {
            case .day:
                VStack(spacing: 3) {
                    Text(selectedDate, format: .dateTime.weekday(.wide))
                        .font(DS.Typography.caption)
                        .foregroundStyle(DS.Colors.textSecondary)
                    Text(selectedDate, format: .dateTime.day().month(.wide).year())
                        .font(DS.Typography.subheading)
                        .foregroundStyle(DS.Colors.textPrimary)
                        .monospacedDigit()
                        // Largest text: one line, never „Dezem-ber".
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            case .week:
                Text(weekRangeLabel)
                    .font(DS.Typography.subheading)
                    .foregroundStyle(DS.Colors.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            case .month:
                // Largest text: one line, never „Dezem-ber" (R3-20).
                Text(selectedDate, format: .dateTime.month(.wide).year())
                    .font(DS.Typography.subheading)
                    .foregroundStyle(DS.Colors.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            }
            .multilineTextAlignment(.center)

            Spacer()

            Button {
                withAnimation(DS.animation) { selectedDate = shift(by: 1) }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.title3)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .padding(8)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, DS.Spacing.horizontal)
        .padding(.vertical, 10)
        .background(DS.Colors.appBackground)
    }

    // MARK: - Helpers

    private var weekStart: Date {
        let cal = Calendar.current
        return cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: selectedDate)) ?? selectedDate
    }

    private var weekRangeLabel: String {
        let cal = Calendar.current
        guard let weekEnd = cal.date(byAdding: .day, value: 6, to: weekStart) else {
            return weekStart.formatted(.dateTime.month(.abbreviated).day())
        }
        let start = weekStart.formatted(.dateTime.month(.abbreviated).day())
        let end   = weekEnd.formatted(.dateTime.month(.abbreviated).day().year())
        return "\(start) – \(end)"
    }

    private func shift(by value: Int) -> Date {
        let cal = Calendar.current
        switch calendarMode {
        case .day:   return cal.date(byAdding: .day,   value: value,      to: selectedDate) ?? selectedDate
        case .week:  return cal.date(byAdding: .day,   value: value * 7,  to: selectedDate) ?? selectedDate
        case .month: return cal.date(byAdding: .month, value: value,      to: selectedDate) ?? selectedDate
        }
    }
}

// MARK: - WeekView

private struct WeekView: View {
    let weekStart: Date
    var onSelectDay: (Date) -> Void = { _ in }

    @Query private var allEvents: [CalendarEvent]
    @Query private var allOccurrences: [RoutineOccurrence]
    @Query(filter: #Predicate<DONNATask> { $0.dueDate != nil }) private var datedTasks: [DONNATask]
    @State private var selectedEvent: CalendarEvent? = nil
    @State private var selectedTask: DONNATask?

    private var days: [Date] {
        (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: weekStart) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    WeekDayRow(day: day,
                               events: eventsOn(day),
                               tasks: datedTasks.filter { $0.status != .cancelled && Calendar.current.isDate($0.dueDate ?? .distantPast, inSameDayAs: day) },
                               occurrences: occurrencesOn(day),
                               onEventTap: { selectedEvent = $0 },
                               onTaskTap: { selectedTask = $0 },
                               onDayTap: { onSelectDay(day) })
                    Rectangle()
                        .fill(DS.Colors.separator)
                        .frame(height: 1)
                }
            }
        }
        .scrollIndicators(.hidden)
        .sheet(item: $selectedTask) { task in TaskEditorSheet(task: task) }
        .sheet(item: $selectedEvent) { event in
            AnyEventSheet(event: event)
        }
    }

    private func eventsOn(_ day: Date) -> [CalendarEvent] {
        (allEvents + ExternalCalendars.shared.events)
            .filter { $0.occurs(on: day) }
            .sorted { $0.startTime < $1.startTime }
    }

    private func occurrencesOn(_ day: Date) -> [RoutineOccurrence] {
        allOccurrences
            .filter { $0.routine != nil && $0.isShown() && Calendar.current.isDate($0.scheduledDate, inSameDayAs: day) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }
}

private struct WeekDayRow: View {
    let day: Date
    let events: [CalendarEvent]
    let tasks: [DONNATask]
    let occurrences: [RoutineOccurrence]
    let onEventTap: (CalendarEvent) -> Void
    let onTaskTap: (DONNATask) -> Void
    let onDayTap: () -> Void

    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(day, format: .dateTime.weekday(.wide).day().month(.abbreviated))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isToday ? DS.Colors.warmAccent : DS.Colors.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: onDayTap)

            ForEach(lines) { line in lineView(line) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DS.Spacing.horizontal)
        .padding(.vertical, 10)
        .background(isToday ? DS.Colors.warmAccent.opacity(0.06) : Color.clear)
    }

    private struct Line: Identifiable {
        let id: UUID
        let title: String
        var icon = "circle.fill"
        let color: Color
        /// nil = no time of day, listed first.
        let time: Date?
        var isDone = false
        let action: () -> Void
    }

    /// Everything of the day in the order it happens.
    private var lines: [Line] {
        let fromEvents = events.map { event in
            Line(id: event.id, title: event.title, color: event.isExternal ? DS.Colors.textTertiary : DS.Colors.warmAccent,
                 time: event.isAnnual || event.spansWholeDay ? nil : event.startTime) { onEventTap(event) }
        }
        let fromTasks = tasks.map { task in
            let done = task.status == .completed
            return Line(id: task.id, title: task.title, icon: done ? "checkmark.circle.fill" : "circle",
                        color: done ? DS.Colors.success : DS.Colors.priority(task.priority),
                        time: task.dueTimeIncluded ? task.dueDate : nil, isDone: done) { onTaskTap(task) }
        }
        let fromRoutines = occurrences.map { occ in
            let done = occ.status == .completed
            return Line(id: occ.id, title: occ.title, icon: done ? "checkmark.circle.fill" : occ.status == .skipped ? "minus.circle" : "arrow.clockwise",
                        color: done ? DS.Colors.success : occ.status == .skipped ? DS.Colors.textTertiary : DS.Colors.category(occ.routine?.category ?? .custom),
                        time: NotificationPlanner.hasTime(occ) ? occ.scheduledDate : nil,
                        isDone: occ.status != .scheduled, action: onDayTap)
        }
        let all = fromEvents + fromTasks + fromRoutines
        return all.filter { $0.time == nil } + all.filter { $0.time != nil }.sorted { $0.time! < $1.time! }
    }

    private func lineView(_ line: Line) -> some View {
        Button(action: line.action) {
            HStack(spacing: 8) {
                Image(systemName: line.icon)
                    .font(line.icon == "circle.fill" ? .system(size: 7) : .caption2)
                    .foregroundStyle(line.color)
                    .frame(width: 14)
                Text(line.title)
                    .font(.subheadline)
                    .lineLimit(1)
                    .foregroundStyle(line.isDone ? DS.Colors.textSecondary : DS.Colors.textPrimary)
                Spacer()
                if let time = line.time {
                    Text(time, format: .dateTime.hour().minute())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(DS.Colors.textSecondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - MonthView

private struct MonthView: View {
    let month: Date
    var onSelectDay: (Date) -> Void = { _ in }

    @Query private var allEvents: [CalendarEvent]
    @Query(filter: #Predicate<DONNATask> { $0.dueDate != nil }) private var datedTasks: [DONNATask]
    /// iPhone cell height, grows with the text.
    @ScaledMetric(relativeTo: .callout) private var phoneCell: CGFloat = 52

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
    /// German two-letter weekday names, rotated to the calendar's first weekday so the
    /// header lines up with `gridDays` (Monday-first in German regions, Sunday-first in US).
    private var weekdaySymbols: [String] {
        let symbols = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
        let first = Calendar.current.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// The Mac has room for titles; on the iPhone a day only gets a dot.
    private func cellHeight(in height: CGFloat) -> CGFloat {
        #if os(macOS)
        max(64, (height - 8) / CGFloat(max(1, gridDays.count / 7)) - 2)
        #else
        // Grows with the text, but a month must still fit on one screen.
        min(phoneCell, 76)
        #endif
    }

    var body: some View {
        VStack(spacing: 0) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(weekdaySymbols, id: \.self) { sym in
                    Text(sym)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DS.Colors.textTertiary)
                        .lineLimit(1)
                        .frame(minHeight: 28)
                }
            }
            .padding(.horizontal, DS.Spacing.horizontal)

            Rectangle().fill(DS.Colors.separator).frame(height: 1)

            GeometryReader { geo in
            let height = cellHeight(in: geo.size.height)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(gridDays.indices, id: \.self) { i in
                        if let day = gridDays[i] {
                            MonthDayCell(day: day, titles: titles(on: day), height: height)
                                .contentShape(Rectangle())
                                .onTapGesture { onSelectDay(day) }
                        } else {
                            Color.clear.frame(height: height)
                        }
                    }
                }
                .padding(.horizontal, DS.Spacing.horizontal)
                .padding(.top, 4)
            }
            .scrollIndicators(.hidden)
            }
        }
        // Seven columns: past this size the numbers would not fit their circles.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var gridDays: [Date?] {
        let cal = Calendar.current
        guard
            let firstDay = cal.date(from: cal.dateComponents([.year, .month], from: month)),
            let range = cal.range(of: .day, in: .month, for: month)
        else { return [] }

        let firstWeekday = (cal.component(.weekday, from: firstDay) - cal.firstWeekday + 7) % 7
        var days: [Date?] = Array(repeating: nil, count: firstWeekday)
        for offset in 0..<range.count {
            days.append(cal.date(byAdding: .day, value: offset, to: firstDay))
        }
        while days.count % 7 != 0 { days.append(nil) }
        return days
    }

    /// Events and open tasks. Routines stay out: with a daily one every day had a dot.
    private func titles(on day: Date) -> [String] {
        let events = (allEvents + ExternalCalendars.shared.events).filter { $0.occurs(on: day) }.sorted { $0.startTime < $1.startTime }.map(\.title)
        let tasks = datedTasks.filter { $0.status == .open && Calendar.current.isDate($0.dueDate ?? .distantPast, inSameDayAs: day) }.map(\.title)
        return events + tasks
    }
}

private struct MonthDayCell: View {
    let day: Date
    let titles: [String]
    let height: CGFloat

    private var isToday: Bool { Calendar.current.isDateInToday(day) }
    @ScaledMetric(relativeTo: .callout) private var circle: CGFloat = 28

    private var number: some View {
        Text(day, format: .dateTime.day())
            .font(.callout.monospacedDigit())
            .foregroundStyle(isToday ? DS.Colors.onAccent : DS.Colors.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: circle, height: circle)
            .background(isToday ? DS.Colors.warmAccent : Color.clear, in: Circle())
    }

    #if os(macOS)
    private var room: Int { max(1, Int((height - 34) / 17)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            number
            // One line is kept for „+2", so nothing disappears unnoticed.
            ForEach(Array(titles.prefix(titles.count > room ? room - 1 : room).enumerated()), id: \.offset) { _, title in
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(DS.Colors.textPrimary)
                    .padding(.horizontal, 5)
                    .frame(maxWidth: .infinity, minHeight: 15, alignment: .leading)
                    .background(DS.Colors.warmAccent.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
            }
            if titles.count > room {
                Text("+\(titles.count - room + 1)").font(.caption2).foregroundStyle(DS.Colors.textSecondary).padding(.leading, 5)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .background(DS.Colors.backgroundSecondary.opacity(0.6), in: RoundedRectangle(cornerRadius: DS.Radius.chip))
    }
    #else
    var body: some View {
        VStack(spacing: 2) {
            number
            Circle()
                .fill(titles.isEmpty ? Color.clear : DS.Colors.warmAccent)
                .frame(width: 5, height: 5)
        }
        .frame(height: height)
    }
    #endif
}

// MARK: - Preview

#Preview {
    let schema = Schema([CalendarEvent.self, RoutineOccurrence.self, Routine.self])
    let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: schema, configurations: [config])
    return CalendarView().modelContainer(container)
}
