import SwiftUI
import SwiftData

struct RoutineListView: View {
    @Query private var occurrences: [RoutineOccurrence]
    @Query(sort: \Routine.title) private var routines: [Routine]
    @Environment(\.modelContext) private var modelContext
    @State private var isCreating = false

    private var today: [RoutineOccurrence] {
        occurrences
            .filter { $0.routine != nil && Calendar.current.isDateInToday($0.scheduledDate) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    var body: some View {
        NavigationStack {
            Group {
                if routines.isEmpty {
                    emptyState
                } else {
                    List {
                        daySection("Heute", today.filter { $0.status == .scheduled })
                        daySection("Erledigt", today.filter { $0.status == .completed })
                        daySection("Heute ausgelassen", today.filter { $0.status == .skipped || $0.status == .rescheduled })
                        // Every routine stays reachable, whether or not it is due today.
                        Section {
                            ForEach(routines) { routine in
                                // Invisible link behind the card: the system arrow would sit outside of it.
                                RoutineRow(routine: routine)
                                    .background { NavigationLink("") { RoutineDetailView(routine: routine) }.opacity(0) }
                                    .donnaListRow()
                            }
                        } header: {
                            DonnaSectionHeader("Alle Routinen")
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
                    Button { isCreating = true } label: { Label("Neue Routine", systemImage: "plus") }
                        .tint(DS.Colors.warmAccent)
                }
            }
            .sheet(isPresented: $isCreating) { RoutineEditorSheet() }
        }
    }

    private var emptyState: some View {
        VStack(spacing: DS.Spacing.vertical) {
            Image(systemName: "arrow.clockwise").font(.largeTitle).foregroundStyle(DS.Colors.warmAccent)
            Text("Noch keine Routinen").font(DS.Typography.subheading).foregroundStyle(DS.Colors.textPrimary)
            Text("Eine Routine ist etwas, das regelmäßig wiederkommt, zum Beispiel Sport oder Lernen.")
                .font(DS.Typography.caption)
                .foregroundStyle(DS.Colors.textSecondary)
                .multilineTextAlignment(.center)
            ChoiceChip(label: "Routine anlegen", isOn: true) { isCreating = true }
        }
        .padding(DS.Spacing.section)
    }

    @ViewBuilder
    private func daySection(_ title: String, _ items: [RoutineOccurrence]) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { occ in
                    OccurrenceRow(occurrence: occ).donnaListRow()
                }
            } header: {
                DonnaSectionHeader(title)
            }
        }
    }
}

// MARK: - Rows

struct DonnaSectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(DS.Colors.warmAccent)
            .textCase(nil)
    }
}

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

    private var isSettled: Bool { occurrence.status != .scheduled }

    var body: some View {
        HStack(spacing: 4) {
            CheckCircle(isDone: occurrence.status == .completed, label: occurrence.routine?.title ?? "Routine") {
                run(occurrence.status == .completed ? .reopenOccurrence(id: occurrence.id) : .completeOccurrence(id: occurrence.id))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(occurrence.routine?.title ?? "Routine")
                    .foregroundStyle(isSettled ? DS.Colors.textSecondary : DS.Colors.textPrimary)
                HStack(spacing: 8) {
                    if NotificationPlanner.hasTime(occurrence) {
                        Text(occurrence.scheduledDate, format: .dateTime.hour().minute())
                    }
                    if let minutes = occurrence.routine?.durationMinutes { Text("\(minutes) Min") }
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
                    Button("Heute auslassen") { run(.skipOccurrence(id: occurrence.id, reason: nil)) }
                    Button("Eine Stunde später") { run(.rescheduleOccurrence(id: occurrence.id, newDate: later)) }
                        .disabled(!NotificationPlanner.hasTime(occurrence) || !Calendar.current.isDateInToday(later))
                }
            } label: {
                Image(systemName: "ellipsis")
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
                    if routine.isActive, let time = routine.preferredTimeOfDay {
                        Text(time, format: .dateTime.hour().minute())
                    }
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
