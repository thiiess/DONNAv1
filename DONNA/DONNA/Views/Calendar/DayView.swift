import SwiftUI
import SwiftData

struct DayView: View {
    let date: Date

    @Query private var allEvents: [CalendarEvent]
    @Query private var allOccurrences: [RoutineOccurrence]
    @Query(filter: #Predicate<DONNATask> { $0.dueDate != nil }) private var datedTasks: [DONNATask]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedEvent: CalendarEvent? = nil
    @State private var selectedTask: DONNATask?
    @State private var selectedOccurrence: RoutineOccurrence?
    @State private var editedRoutine: Routine?
    @State private var timedOccurrence: RoutineOccurrence?
    @State private var learning: LearnSession?
    @Query(filter: #Predicate<ChatMessage> { $0.tabRaw != nil && $0.actionsJSON != nil }) private var hints: [ChatMessage]

    /// Entries a waiting hint is about get a small lamp.
    private var hinted: Set<UUID> { Set(hints.compactMap { HintPayload(message: $0)?.entries }.flatMap { $0 }) }

    /// Starts at 6:00, or earlier if something happens earlier that day.
    private var startHour: Int {
        let cal = Calendar.current
        let hours = timedEvents.map { cal.component(.hour, from: visibleTimes($0).start) }
            + timedOccurrences.map { cal.component(.hour, from: $0.scheduledDate) }
            + checks.map { cal.component(.hour, from: $0.start) }
        return min(6, hours.min() ?? 6)
    }
    private let endHour = 23
    private let hourHeight: CGFloat = 64
    /// Grows with the text, so „15:00" stays whole (R3-20).
    private var timeLabelWidth: CGFloat {
        typeSize.isAccessibilitySize ? 76 : typeSize >= .xxLarge ? 56 : 44
    }

    private var totalHeight: CGFloat {
        CGFloat(endHour - startHour + 1) * hourHeight
    }

    private var dayEvents: [CalendarEvent] {
        (allEvents + ExternalCalendars.shared.events)
            .filter { $0.occurs(on: date) || $0.carriesOver(into: date) }
            .sorted { $0.startTime < $1.startTime }
    }

    /// All-day and annual entries are day markers, not time blocks — they live in a
    /// banner above the grid instead of covering the whole timeline.
    private var allDayEvents: [CalendarEvent] {
        dayEvents.filter { $0.isAnnual || $0.spansWholeDay }
    }

    private var timedEvents: [CalendarEvent] {
        dayEvents.filter { !$0.isAnnual && !$0.spansWholeDay }
    }

    /// The part of an event that lies on this day.
    private func visibleTimes(_ event: CalendarEvent) -> (start: Date, end: Date) {
        let cal = Calendar.current
        let midnight = cal.startOfDay(for: date)
        let next = cal.date(byAdding: .day, value: 1, to: midnight) ?? event.endTime
        return (max(event.startTime, midnight), min(event.endTime, next))
    }

    /// Occurrences whose routine was deleted (`routine == nil`) are leftovers and would
    /// otherwise render as anonymous "Routine" blocks.
    private var dayOccurrences: [RoutineOccurrence] {
        allOccurrences
            .filter { $0.routine != nil && $0.isShown() }
            .filter { Calendar.current.isDate($0.scheduledDate, inSameDayAs: date) || ($0.isOverdue && Calendar.current.isDateInToday(date)) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    /// Routines without a time of day are listed above the grid, not drawn at midnight.
    private var timedOccurrences: [RoutineOccurrence] { dayOccurrences.filter { $0.kind == .build && NotificationPlanner.hasTime($0) } }
    private var untimedOccurrences: [RoutineOccurrence] { dayOccurrences.filter { $0.isOverdue || !NotificationPlanner.hasTime($0) } }
    /// What falls on the same time is one line.
    private var mustGroups: [[RoutineOccurrence]] {
        Dictionary(grouping: dayOccurrences.filter { $0.kind == .must && NotificationPlanner.hasTime($0) }, by: \.scheduledDate)
            .sorted { $0.key < $1.key }.map { $0.value.sorted { $0.title < $1.title } }
    }

    private var dueTasks: [DONNATask] {
        datedTasks
            .filter { $0.status != .cancelled && Calendar.current.isDate($0.dueDate ?? .distantPast, inSameDayAs: date) }
            .sorted { ($0.dueDate ?? date, $0.title) < ($1.dueDate ?? date, $1.title) }
    }

    /// A point in time rather than a stretch: tablets at nine, a task due at six. Drawn in the
    /// grid at that time as one line to tick off.
    private struct Check: Identifiable {
        let id: UUID
        let start: Date
        let title: String
        let isDone: Bool
        let toggle: () -> Void
        let open: () -> Void
    }
    private static let checkHeight: CGFloat = 30

    private var checks: [Check] {
        let must = mustGroups.compactMap { group -> Check? in
            guard let first = group.first else { return nil }
            let done = group.allSatisfy { $0.status == .completed }
            return Check(id: first.id, start: first.scheduledDate, title: group.map(\.title).joined(separator: ", "), isDone: done, toggle: {
                if done { group.forEach { run(.reopenOccurrence(id: $0.id)) } }
                else { run(.completeOccurrences(ids: group.filter { $0.status != .completed }.map(\.id))) }
            }, open: { selectedOccurrence = group.first { $0.status == .scheduled } ?? first })
        }
        let due = dayOccurrences.filter { $0.kind == .due && !$0.isOverdue && NotificationPlanner.hasTime($0) }.map { occ in
            Check(id: occ.id, start: occ.scheduledDate, title: occ.title, isDone: occ.status == .completed,
                  toggle: { run(occ.status == .completed ? .reopenOccurrence(id: occ.id) : .completeOccurrence(id: occ.id)) }, open: { selectedOccurrence = occ })
        }
        let tasks = dueTasks.filter(\.dueTimeIncluded).compactMap { task in
            task.dueDate.map { Check(id: task.id, start: $0, title: task.title, isDone: task.status == .completed,
                                     toggle: { run(task.status == .completed ? .reopenTask(id: task.id) : .completeTask(id: task.id)) }, open: { selectedTask = task }) }
        }
        return must + due + tasks
    }

    private enum TimelineID: Hashable {
        case event(UUID)
        case occurrence(UUID)
        case check(UUID)
    }

    /// Side-by-side lanes for everything drawn on the grid, events and routines together.
    private var slots: [TimelineID: DayTimelineLayout.Slot] {
        var items = timedEvents.map {
            DayTimelineLayout.Input(id: TimelineID.event($0.id), start: visibleTimes($0).start, end: visibleTimes($0).end)
        }
        items += timedOccurrences.map {
            DayTimelineLayout.Input(
                id: TimelineID.occurrence($0.id),
                start: $0.scheduledDate,
                end: $0.scheduledDate.addingTimeInterval(TimeInterval(occurrenceMinutes($0) * 60))
            )
        }
        items += checks.map {
            DayTimelineLayout.Input(id: TimelineID.check($0.id), start: $0.start, end: $0.start.addingTimeInterval(TimeInterval(Self.checkHeight / hourHeight * 3600)))
        }
        return DayTimelineLayout.slots(for: items, minimumDuration: TimeInterval(24 / hourHeight * 3600))
    }

    private let laneGap: CGFloat = 2

    /// The hour to show first: now on today, otherwise shortly before the first entry.
    private var focusHour: Int {
        let cal = Calendar.current
        #if DEBUG
        // `-donna_focus 14` in demo mode: screenshots of an earlier hour.
        if TestEnvironment.isDemo, UserDefaults.standard.object(forKey: "donna_focus") != nil { return max(startHour, UserDefaults.standard.integer(forKey: "donna_focus")) }
        #endif
        if cal.isDateInToday(date) { return max(startHour, cal.component(.hour, from: .now) - 1) }
        let first = (timedEvents.map { visibleTimes($0).start } + timedOccurrences.map(\.scheduledDate) + checks.map(\.start)).min()
        return max(startHour, (first.map { cal.component(.hour, from: $0) } ?? 8) - 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !allDayEvents.isEmpty || !untimedOccurrences.isEmpty || dueTasks.contains(where: { !$0.dueTimeIncluded }) {
                allDayBanner
            }
            ScrollViewReader { proxy in
            ScrollView {
                HStack(alignment: .top, spacing: 0) {
                    timeLabels
                        // Largest text: „15:00" stays whole in its column, which grows with it.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .frame(width: timeLabelWidth)

                    ZStack(alignment: .topLeading) {
                        gridLines
                        GeometryReader { geo in
                            let currentSlots = slots
                            ZStack(alignment: .topLeading) {
                                eventOverlays(width: geo.size.width, slots: currentSlots)
                                occurrenceOverlays(width: geo.size.width, slots: currentSlots)
                                checkOverlays(width: geo.size.width, slots: currentSlots)
                                learnOverlays(width: geo.size.width, slots: currentSlots)
                                nowLine
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: totalHeight)
                    .clipped()
                }
                .padding(.top, 8)
                .padding(.horizontal, DS.Spacing.horizontal)
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(focusHour, anchor: .top) }
            .onChange(of: date) { _, _ in proxy.scrollTo(focusHour, anchor: .top) }
            }
        }
        .background(DS.Colors.backgroundPrimary)
        .sheet(item: $selectedEvent) { event in AnyEventSheet(event: event) }
        .sheet(item: $learning) { LearnSheet(id: $0.id) }
        .sheet(item: $selectedTask) { task in TaskEditorSheet(task: task) }
        .sheet(item: $timedOccurrence) { OccurrenceTimeSheet(occurrence: $0) }
        .sheet(item: $editedRoutine) { routine in RoutineEditorSheet(routine: routine) }
        .confirmationDialog(selectedOccurrence?.title ?? "Routine",
                            isPresented: Binding(get: { selectedOccurrence != nil }, set: { if !$0 { selectedOccurrence = nil } }),
                            titleVisibility: .visible, presenting: selectedOccurrence) { occ in
            if occ.status == .scheduled {
                Button("Erledigt") { run(.completeOccurrence(id: occ.id)) }
                if occ.kind == .build, occ.minutes > 15 { Button("Heute nur klein (10 Min)") { run(.shrinkOccurrence(id: occ.id, minutes: 10)) } }
                Button("Uhrzeit und Ort …") { timedOccurrence = occ }
                Button("Auslassen") { run(.skipOccurrence(id: occ.id, reason: nil)) }
            } else {
                Button("Wieder öffnen") { run(.reopenOccurrence(id: occ.id)) }
            }
            Button("Routine bearbeiten") { editedRoutine = occ.routine }
        }
    }

    private func run(_ command: DONNACommand) {
        withAnimation(DS.animation) { _ = CommandHandler(modelContext: modelContext).execute(command) }
    }

    // MARK: - Sub-views

    /// A thin line at the current time, today only.
    @ViewBuilder
    private var nowLine: some View {
        if Calendar.current.isDateInToday(date) {
            TimelineView(.everyMinute) { context in
                if Calendar.current.component(.hour, from: context.date) >= startHour {
                Rectangle()
                    .fill(DS.Colors.warmAccent)
                    .frame(height: 1.5)
                    .overlay(alignment: .leading) { Circle().fill(DS.Colors.warmAccent).frame(width: 7, height: 7) }
                    .offset(y: yOffset(for: context.date))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// `lines`: in the strip above the grid a long name may take two lines; on the timeline it has one.
    private func settledRow(_ title: String, time: Date? = nil, lines: Int = 1, isDone: Bool, toggle: @escaping () -> Void, open: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            CheckCircle(isDone: isDone, label: title, action: toggle)
                .scaleEffect(0.8)
                .frame(width: 36, height: 32)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(isDone ? DS.Colors.textSecondary : DS.Colors.textPrimary)
                .lineLimit(lines)
                .fixedSize(horizontal: false, vertical: lines > 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: open)
            // Largest text (R2-15): the name needs the room, the place on the timeline says the time.
            if let time, !typeSize.isAccessibilitySize {
                Text(time, format: .dateTime.hour().minute())
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(DS.Colors.textSecondary)
                    .padding(.trailing, 10)
            }
        }
        .background(DS.Colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.chip))
    }

    private var allDayBanner: some View {
        HStack(alignment: .top, spacing: 0) {
            Text("ganzt.")
                .font(.caption2)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .foregroundStyle(DS.Colors.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: timeLabelWidth, alignment: .trailing)
                .padding(.trailing, 6)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(allDayEvents) { event in
                    HStack(spacing: 6) {
                        if event.isAnnual {
                            Image(systemName: "gift")
                                .font(.caption2)
                                .foregroundStyle(DS.Colors.warmAccent)
                        }
                        // Largest text (before run 3): a long name takes two lines instead of „Geburtstag…".
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.title)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(DS.Colors.textPrimary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            if event.isMultiDay, typeSize.isAccessibilitySize {
                                Text("bis \(event.endTime, format: .dateTime.day().month(.abbreviated))")
                                    .font(.caption)
                                    .foregroundStyle(DS.Colors.textSecondary)
                            }
                        }
                        Spacer(minLength: 0)
                        if event.isMultiDay, !typeSize.isAccessibilitySize {
                            Text("bis \(event.endTime, format: .dateTime.day().month(.abbreviated))")
                                .font(.caption)
                                .foregroundStyle(DS.Colors.textSecondary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.chip)
                            .fill(event.isExternal ? DS.Colors.backgroundTertiary : DS.Colors.warmAccent.opacity(0.15))
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { selectedEvent = event }
                }
                ForEach(dueTasks.filter { !$0.dueTimeIncluded }) { task in
                    settledRow(task.title, lines: 2, isDone: task.status == .completed,
                               toggle: { run(task.status == .completed ? .reopenTask(id: task.id) : .completeTask(id: task.id)) },
                               open: { selectedTask = task })
                }
                ForEach(untimedOccurrences) { occ in
                    settledRow(occ.title, lines: 2, isDone: occ.status == .completed,
                               toggle: { run(occ.status == .completed ? .reopenOccurrence(id: occ.id) : .completeOccurrence(id: occ.id)) },
                               open: { selectedOccurrence = occ })
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, DS.Spacing.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Colors.separator).frame(height: 1)
        }
    }

    /// Horizontal position and width for an item's lane inside a grid of `width` points.
    private func laneFrame(_ slot: DayTimelineLayout.Slot?, width: CGFloat) -> (x: CGFloat, width: CGFloat) {
        let slot = slot ?? DayTimelineLayout.Slot(column: 0, columnCount: 1)
        let laneWidth = width / CGFloat(slot.columnCount)
        return (CGFloat(slot.column) * laneWidth + laneGap, max(0, laneWidth - laneGap * 2))
    }

    private var timeLabels: some View {
        VStack(spacing: 0) {
            ForEach(startHour...endHour, id: \.self) { hour in
                Text(String(format: "%02d:00", hour))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(DS.Colors.textTertiary)
                    // The column is narrow: with large system text it would wrap.
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.top, 2)
                    // Padding inside the fixed height: outside it added 2 pt per hour and
                    // pushed the labels away from the grid (half an hour by the evening).
                    .frame(height: hourHeight, alignment: .top)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 6)
                    .id(hour)
            }
        }
    }

    private var gridLines: some View {
        VStack(spacing: 0) {
            ForEach(startHour...endHour, id: \.self) { _ in
                Rectangle()
                    .fill(DS.Colors.separator)
                    .frame(maxWidth: .infinity)
                    .frame(height: 1)
                Color.clear
                    .frame(height: hourHeight - 1)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// One look for everything on the grid: quiet surface, coloured edge. Events carry
    /// the accent, routines the colour of their area.
    private func block(color: Color, icon: String?, title: String, isQuiet: Bool = false, start: Date, isEnd: Bool = false, place: String? = nil, height: CGFloat, hasHint: Bool = false) -> some View {
        ZStack(alignment: .topLeading) {
            DS.Colors.backgroundTertiary
            Rectangle().fill(color).frame(width: 3).frame(maxHeight: .infinity)
            let titleRow = HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.caption2).foregroundStyle(color) }
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isQuiet ? DS.Colors.textSecondary : DS.Colors.textPrimary)
                    .lineLimit(height > 60 ? 2 : 1)
                if hasHint {
                    Spacer(minLength: 0)
                    Image(systemName: "lightbulb.fill").font(.caption2).foregroundStyle(DS.Colors.warmAccent).accessibilityLabel("Hinweis")
                }
            }
            let time = Text(isEnd ? "bis \(start, format: .dateTime.hour().minute())" : "\(start, format: .dateTime.hour().minute())")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(DS.Colors.textSecondary)
            // Largest text (R2-15): the title always comes first; time and place only while they fit.
            ViewThatFits(in: .vertical) {
                if height > 56, let place, !place.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        titleRow
                        time
                        Label(place, systemImage: "mappin").font(.caption2).foregroundStyle(DS.Colors.textSecondary).lineLimit(1).labelStyle(.titleAndIcon)
                    }
                }
                if height > 40 {
                    VStack(alignment: .leading, spacing: 2) { titleRow; time }
                }
                titleRow
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .padding(.vertical, 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.chip))
    }

    @ViewBuilder
    private func eventOverlays(width: CGFloat, slots: [TimelineID: DayTimelineLayout.Slot]) -> some View {
        ForEach(timedEvents) { event in
            let part = visibleTimes(event)
            let isCarriedOver = event.carriesOver(into: date)
            let yOff = yOffset(for: part.start)
            let h = max(24, eventHeight(start: part.start, end: part.end))
            let lane = laneFrame(slots[.event(event.id)], width: width)
            if let prep = event.prepTimeMinutes, prep > 0, !isCarriedOver {
                // Preparation time: a quiet dashed block right above the event.
                let prepStart = event.startTime.addingTimeInterval(TimeInterval(-prep * 60))
                let prepHeight = CGFloat(prep) / 60.0 * hourHeight
                RoundedRectangle(cornerRadius: DS.Radius.chip)
                    .strokeBorder(DS.Colors.warmAccent.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .background(DS.Colors.warmAccent.opacity(0.06), in: RoundedRectangle(cornerRadius: DS.Radius.chip))
                    .overlay(alignment: .topLeading) {
                        if prepHeight >= 18 {
                            Text("Vorbereitung")
                                .font(.caption2)
                                .foregroundStyle(DS.Colors.warmAccent.opacity(0.8))
                                .padding(.horizontal, 8)
                                .padding(.top, 3)
                        }
                    }
                    .frame(width: lane.width, height: max(8, prepHeight - 2))
                    .offset(x: lane.x, y: yOffset(for: prepStart))
                    .allowsHitTesting(false)
            }
            block(color: event.isExternal ? DS.Colors.textTertiary : DS.Colors.warmAccent, icon: event.recurrence != nil ? "repeat" : nil,
                  title: event.title, isQuiet: event.isExternal, start: isCarriedOver ? event.endTime : event.startTime, isEnd: isCarriedOver, place: event.location, height: h, hasHint: hinted.contains(event.id))
            .frame(width: lane.width, height: h)
            .contentShape(Rectangle())
            .offset(x: lane.x, y: yOff)
            .onTapGesture { selectedEvent = event }
        }
    }

    @ViewBuilder
    private func occurrenceOverlays(width: CGFloat, slots: [TimelineID: DayTimelineLayout.Slot]) -> some View {
        ForEach(timedOccurrences) { occ in
            let yOff = yOffset(for: occ.scheduledDate)
            let h = max(24, occurrenceHeight(occ))
            let lane = laneFrame(slots[.occurrence(occ.id)], width: width)
            let settled = occ.status != .scheduled
            block(color: occ.status == .completed ? DS.Colors.success : DS.Colors.category(occ.routine?.category ?? .custom).opacity(settled ? 0.4 : 1),
                  icon: occ.status == .completed ? "checkmark.circle.fill" : occ.routine?.category.icon,
                  title: occ.title, isQuiet: settled, start: occ.scheduledDate, place: occ.place, height: h, hasHint: hinted.contains(occ.id))
                .frame(width: lane.width, height: h)
                .contentShape(Rectangle())
                .offset(x: lane.x, y: yOff)
                .onTapGesture { selectedOccurrence = occ }
                .animation(DS.animation, value: occ.status)
        }
    }

    @ViewBuilder
    private func checkOverlays(width: CGFloat, slots: [TimelineID: DayTimelineLayout.Slot]) -> some View {
        ForEach(checks) { check in
            let slot = slots[.check(check.id)], lane = laneFrame(slot, width: width)
            // Beside something else the name needs the room; the place says the time.
            settledRow(check.title, time: (slot?.columnCount ?? 1) > 1 ? nil : check.start, isDone: check.isDone, toggle: check.toggle, open: check.open)
                .frame(width: lane.width, height: Self.checkHeight)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.chip))
                .offset(x: lane.x, y: yOffset(for: check.start))
        }
    }

    @ViewBuilder
    private func learnOverlays(width: CGFloat, slots: [TimelineID: DayTimelineLayout.Slot]) -> some View {
        ForEach(LearnBoard.shared.sessions.filter { Calendar.current.isDate($0.start, inSameDayAs: date) && Calendar.current.isDate($0.end, inSameDayAs: date) }) { session in
            if let slot = slots[.event(session.id)] ?? slots[.occurrence(session.id)] {
                let lane = laneFrame(slot, width: width)
                LearnBands(session: session, width: lane.width, yOffset: yOffset(for:)) { learning = session }
                    .offset(x: lane.x)
            }
        }
    }

    // MARK: - Calculations

    private func yOffset(for date: Date) -> CGFloat {
        let cal = Calendar.current
        let hour = cal.component(.hour, from: date)
        let minute = cal.component(.minute, from: date)
        let totalMinutes = (hour - startHour) * 60 + minute
        return max(0, CGFloat(totalMinutes) / 60.0 * hourHeight)
    }

    private func eventHeight(start: Date, end: Date) -> CGFloat {
        let minutes = max(15.0, end.timeIntervalSince(start) / 60.0)
        return CGFloat(minutes) / 60.0 * hourHeight
    }

    private func occurrenceMinutes(_ occ: RoutineOccurrence) -> Int {
        max(15, occ.minutes)
    }

    private func occurrenceHeight(_ occ: RoutineOccurrence) -> CGFloat {
        CGFloat(occurrenceMinutes(occ)) / 60.0 * hourHeight
    }
}

#Preview {
    let schema = Schema([CalendarEvent.self, RoutineOccurrence.self, Routine.self])
    let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: schema, configurations: [config])
    return DayView(date: .now).modelContainer(container)
}
