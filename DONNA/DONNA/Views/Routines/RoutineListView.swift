import SwiftUI
import SwiftData

struct RoutineListView: View {
    @Query private var occurrences: [RoutineOccurrence]
    @Query(sort: \Routine.title) private var routines: [Routine]
    @Environment(\.modelContext) private var modelContext
    @State private var isCreating = false
    @State private var showsSky = false
    /// „Alle Routinen" is folded: today's rows already show most of them (R3-25).
    @State private var showsAll = false
    @State private var router = AppRouter.shared
    @AppStorage(EveningRecap.closedKey) private var recapClosedOn = ""

    private var today: [RoutineOccurrence] {
        occurrences
            .filter { $0.routine != nil && (Calendar.current.isDateInToday($0.scheduledDate) || $0.isOverdue || ($0.kind == .due && $0.completedAt.map(Calendar.current.isDateInToday) == true)) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    var body: some View {
        NavigationStack {
            Group {
                if routines.isEmpty {
                    emptyState
                } else {
                    // Shown in „Noch offen für heute" above: not a second time in the list (R2-22).
                    let onCard = Set(MustCard.shown(in: occurrences, closedOn: recapClosedOn, focus: router.focusedOccurrence,
                                                    now: OpenQuestionCard.clock(Date())).map(\.id))
                    List {
                        // One row: empty ones would leave gaps.
                        VStack(spacing: 0) {
                            LearnBar()
                            TopCard(tab: .routines)
                        }
                            .padding(.horizontal, -DS.Spacing.horizontal)
                            .donnaListRow()
                        daySection("Heute", today.filter { $0.status == .scheduled && !onCard.contains($0.id) })
                        daySection("Erledigt", today.filter { $0.status == .completed })
                        daySection("Heute ausgelassen", today.filter { $0.status == .skipped || $0.status == .rescheduled })
                        // Every routine stays reachable, whether or not it is due today.
                        let open = showsAll || today.isEmpty
                        Section {
                            if open { ForEach(routines) { routine in
                                // Invisible link behind the card: the system arrow would sit outside of it.
                                RoutineRow(routine: routine)
                                    .background { NavigationLink("") { RoutineDetailView(routine: routine) }.opacity(0) }
                                    .donnaListRow()
                            } }
                        } header: {
                            Button { withAnimation(DS.animation) { showsAll.toggle() } } label: {
                                HStack(spacing: 6) {
                                    DonnaSectionHeader("Alle Routinen")
                                    if !today.isEmpty {
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.weight(.semibold))
                                            .rotationEffect(.degrees(open ? 90 : 0))
                                            .foregroundStyle(DS.Colors.textTertiary)
                                    }
                                    Spacer()
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(today.isEmpty)
                            .accessibilityHint(open ? "Zuklappen" : "Aufklappen")
                            .donnaListHeader()
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DS.Colors.appBackground)
            .donnaTitle("Routinen")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showsSky = true } label: { Label("Dein Himmel", systemImage: "moon.stars") }
                        .tint(DS.Colors.warmAccent)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { isCreating = true } label: { Label("Neue Routine", systemImage: "plus") }
                        .tint(DS.Colors.warmAccent)
                }
            }
            .sheet(isPresented: $isCreating) { RoutineEditorSheet() }
            .sheet(isPresented: $showsSky) { SkyScreen() }
        }
    }

    private var emptyState: some View {
        DonnaEmptyState(icon: "arrow.clockwise", title: "Noch keine Routinen",
                        text: "Etwas, das regelmäßig wiederkommt, zum Beispiel Sport oder Lernen. DONNA fragt dich nach und nach, wie es aussehen soll.",
                        button: "Mit DONNA einrichten") { AppRouter.shared.say(RoutineSetup.startLabel) }
    }

    @ViewBuilder
    private func daySection(_ title: String, _ items: [RoutineOccurrence]) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { occ in
                    OccurrenceRow(occurrence: occ).donnaListRow()
                }
            } header: {
                DonnaSectionHeader(title).donnaListHeader()
            }
        }
    }
}

// MARK: - Rows

extension View {
    func donnaListRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: DS.Spacing.horizontal, bottom: 4, trailing: DS.Spacing.horizontal))
    }
}

/// Today's entry: tap the circle to settle it, tap again to undo that.
struct OccurrenceRow: View {
    let occurrence: RoutineOccurrence
    @Environment(\.modelContext) private var modelContext
    @State private var picksTime = false

    private var isSettled: Bool { occurrence.status != .scheduled }

    var body: some View {
        HStack(spacing: 4) {
            CheckCircle(isDone: occurrence.status == .completed, label: occurrence.title) {
                run(occurrence.status == .completed ? .reopenOccurrence(id: occurrence.id) : .completeOccurrence(id: occurrence.id))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(occurrence.title)
                    .foregroundStyle(isSettled ? DS.Colors.textSecondary : DS.Colors.textPrimary)
                HStack(spacing: 8) {
                    if occurrence.kind != .build, occurrence.status == .completed, let done = occurrence.completedAt {
                        Text("Erledigt um \(FlexibleTime.clock(done))")
                    } else if occurrence.kind == .due {
                        Text(occurrence.isOverdue ? "Noch offen" : "Heute fällig")
                    } else if NotificationPlanner.hasTime(occurrence) {
                        Text(occurrence.scheduledDate, format: .dateTime.hour().minute())
                    } else if !isSettled, occurrence.routine?.isFlexible == true {
                        Text("Uhrzeit offen")
                    }
                    if occurrence.kind == .build { Text("\(occurrence.status == .completed ? occurrence.doneMinutes : occurrence.minutes) Min") }
                    if let place = occurrence.place { Text(place).lineLimit(1) }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(DS.Colors.textTertiary)
            }
            Spacer()
            Menu {
                if isSettled {
                    Button("Wieder öffnen") { run(.reopenOccurrence(id: occurrence.id)) }
                } else {
                    Button("Erledigt") { run(.completeOccurrence(id: occurrence.id)) }
                    if occurrence.kind == .build, occurrence.minutes > 15 { Button("Heute nur klein (10 Min)") { run(.shrinkOccurrence(id: occurrence.id, minutes: 10)) } }
                    Button("Uhrzeit und Ort für heute …") { picksTime = true }
                    if occurrence.kind == .due { Button("Morgen") { run(.rescheduleOccurrence(id: occurrence.id, newDate: NotificationActionHandler.dayAfter(occurrence))) } }
                    Button(occurrence.kind == .due ? "Diesmal auslassen" : "Heute auslassen") { run(.skipOccurrence(id: occurrence.id, reason: nil)) }
                    if occurrence.kind == .build { Button("Eine Stunde später") { run(.rescheduleOccurrence(id: occurrence.id, newDate: later)) }
                        .disabled(!NotificationPlanner.hasTime(occurrence) || !Calendar.current.isDateInToday(later)) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(DS.Colors.textTertiary)
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel("Mehr Aktionen")
        }
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .background(DS.Colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.card))
        .sheet(isPresented: $picksTime) { OccurrenceTimeSheet(occurrence: occurrence) }
        #if os(iOS)
        .swipeActions(edge: .trailing) {
            if !isSettled {
                Button("Auslassen") { run(.skipOccurrence(id: occurrence.id, reason: nil)) }
            }
        }
        #endif
    }

    private var later: Date { max(occurrence.scheduledDate, .now).addingTimeInterval(3600) }

    private func run(_ command: DONNACommand) {
        withAnimation(DS.animation) { _ = CommandHandler(modelContext: modelContext).execute(command) }
    }
}

private struct RoutineRow: View {
    let routine: Routine

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: routine.category.icon)
                .foregroundStyle(routine.isActive ? DS.Colors.category(routine.category) : DS.Colors.textTertiary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(routine.title).foregroundStyle(routine.isActive ? DS.Colors.textPrimary : DS.Colors.textSecondary)
                HStack(spacing: 8) {
                    Text(routine.isActive ? routine.frequencyLabel : "Pausiert")
                    if routine.isActive, let time = routine.timeLabel { Text(time) }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(DS.Colors.textTertiary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(DS.Colors.textTertiary)
        }
        .padding(.horizontal, DS.Spacing.horizontal)
        .padding(.vertical, DS.Spacing.vertical)
        .background(DS.Colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.card))
    }
}
