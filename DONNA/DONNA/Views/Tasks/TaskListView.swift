import SwiftUI
import SwiftData

struct TaskListView: View {
    @Query private var allTasks: [DONNATask]
    @Environment(\.modelContext) private var modelContext
    @State private var showingCreationSheet = false
    @State private var selectedTask: DONNATask?

    private let priorityOrder: [Priority] = [.high, .medium, .low, .none]

    private var openTasks: [DONNATask] {
        allTasks.filter { $0.status == .open }
    }

    /// Done in the last 7 days: a place to look back and to undo a slip.
    private var recentlyDone: [DONNATask] {
        let from = Date().addingTimeInterval(-7 * 24 * 3600)
        return Array(allTasks
            .filter { $0.status == .completed && ($0.completedAt ?? .distantPast) > from }
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
            .prefix(20))
    }

    /// Same as the „Morgen" button on the reminder; undo in the toast.
    private func moveToTomorrow(_ task: DONNATask) {
        withAnimation(DS.animation) { _ = TaskLater.moveToTomorrow(taskID: task.id, modelContext: modelContext) }
    }

    private func reopen(_ task: DONNATask) {
        withAnimation(DS.animation) { _ = CommandHandler(modelContext: modelContext).execute(.reopenTask(id: task.id)) }
    }

    /// V2-S6 Someday-Stapel: undated tasks wait in „Irgendwann" instead of competing
    /// with dated work. High priority stays up top even without a date.
    static func isSomeday(_ task: DONNATask) -> Bool {
        task.status == .open && task.dueDate == nil && task.priority != .high
    }

    private var somedayTasks: [DONNATask] {
        openTasks.filter(Self.isSomeday).sorted { $0.createdAt < $1.createdAt }
    }

    private var groupedTasks: [(Priority, [DONNATask])] {
        priorityOrder.compactMap { priority in
            let tasks = openTasks
                .filter { $0.priority == priority && !Self.isSomeday($0) }
                .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
            return tasks.isEmpty ? nil : (priority, tasks)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if openTasks.isEmpty && recentlyDone.isEmpty {
                    DonnaEmptyState(icon: "checkmark.circle", title: "Noch keine Aufgaben",
                                    text: "Alles, was du einmal erledigen möchtest. Ein Datum ist nicht nötig.",
                                    button: "Aufgabe anlegen") { showingCreationSheet = true }
                } else {
                    List {
                        ForEach(sections, id: \.title) { section in
                            Section {
                                ForEach(section.tasks) { task in
                                    TaskRow(task: task, waitsFor: task.blocker(in: allTasks)?.title, onOpen: { selectedTask = task }, onComplete: {
                                        withAnimation(DS.animation) { _ = CommandHandler(modelContext: modelContext).execute(.completeTask(id: task.id)) }
                                    })
                                    .donnaListRow()
                                    #if os(iOS)
                                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                        Button {
                                            _ = CommandHandler(modelContext: modelContext)
                                                .execute(.completeTask(id: task.id))
                                        } label: {
                                            Label("Erledigt", systemImage: "checkmark")
                                        }
                                        .tint(DS.Colors.success)
                                        if TaskLater.tomorrowChanges(for: task) != nil {
                                            Button { moveToTomorrow(task) } label: {
                                                Label("Morgen", systemImage: "arrow.right.circle")
                                            }
                                            .tint(DS.Colors.warmAccent)
                                        }
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            _ = CommandHandler(modelContext: modelContext)
                                                .execute(.deleteTask(id: task.id))
                                        } label: {
                                            Label("Löschen", systemImage: "trash")
                                        }
                                    }
                                    #endif
                                    .contextMenu {
                                        Button {
                                            _ = CommandHandler(modelContext: modelContext)
                                                .execute(.completeTask(id: task.id))
                                        } label: {
                                            Label("Als erledigt markieren", systemImage: "checkmark.circle")
                                        }
                                        if TaskLater.tomorrowChanges(for: task) != nil {
                                            Button { moveToTomorrow(task) } label: {
                                                Label("Morgen", systemImage: "arrow.right.circle")
                                            }
                                        }
                                        Divider()
                                        Button(role: .destructive) {
                                            _ = CommandHandler(modelContext: modelContext)
                                                .execute(.deleteTask(id: task.id))
                                        } label: {
                                            Label("Löschen", systemImage: "trash")
                                        }
                                    }
                                }
                            } header: {
                                VStack(alignment: .leading, spacing: 2) {
                                    DonnaSectionHeader(section.title)
                                    if let subtitle = section.subtitle {
                                        Text(subtitle)
                                            .font(.caption2)
                                            .foregroundStyle(DS.Colors.textTertiary)
                                    }
                                }
                                .textCase(nil)
                                .donnaListHeader()
                            }
                        }
                        if !recentlyDone.isEmpty {
                            Section {
                                ForEach(recentlyDone) { task in
                                    TaskRow(task: task, onOpen: { selectedTask = task }, onComplete: { reopen(task) })
                                        .donnaListRow()
                                }
                            } header: {
                                DonnaSectionHeader("Zuletzt erledigt").donnaListHeader()
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(DS.Colors.appBackground)
                    .safeAreaInset(edge: .top, spacing: 0) { HintCard(tab: .tasks) }
                }
            }
            .donnaTitle("Aufgaben")
            .background(DS.Colors.appBackground)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showingCreationSheet = true } label: { Label("Neue Aufgabe", systemImage: "plus") }
                        .tint(DS.Colors.warmAccent)
                }
            }
            .sheet(isPresented: $showingCreationSheet) {
                TaskEditorSheet()
            }
            .sheet(item: $selectedTask) { task in
                TaskEditorSheet(task: task)
            }
        }
    }

    private struct TaskSection {
        let title: String
        let subtitle: String?
        let tasks: [DONNATask]
    }

    private var sections: [TaskSection] {
        var result = groupedTasks.map { TaskSection(title: sectionTitle(for: $0.0), subtitle: nil, tasks: $0.1) }
        if !somedayTasks.isEmpty {
            result.append(TaskSection(title: "Irgendwann", subtitle: "Ohne Datum – kein Druck.", tasks: somedayTasks))
        }
        return result
    }

    private func sectionTitle(for priority: Priority) -> String {
        switch priority {
        case .high:   return "Hohe Priorität"
        case .medium: return "Mittlere Priorität"
        case .low:    return "Niedrige Priorität"
        case .none:   return "Ohne Priorität"
        }
    }
}

// MARK: - Row

private struct TaskRow: View {
    let task: DONNATask
    var waitsFor: String?
    let onOpen: () -> Void
    let onComplete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            CheckCircle(isDone: task.status == .completed, color: DS.Colors.priority(task.priority), label: task.title, action: onComplete)
                .padding(.horizontal, 4)

            // Two buttons side by side, not one inside the other: assistive tools only reached
            // the outer one, so nobody using them could check a task off.
            Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .font(DS.Typography.body)
                    .foregroundStyle(task.status == .completed ? DS.Colors.textSecondary : DS.Colors.textPrimary)

                if let due = task.dueDate {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                            .font(.caption2)
                        Text(dueText(due))
                            .font(.caption.monospacedDigit())
                    }
                    .foregroundStyle(isOverdue(due) ? DS.Colors.destructive : DS.Colors.textSecondary)
                }
                if let waitsFor {
                    HStack(spacing: 4) {
                        Image(systemName: "hourglass").font(.caption2)
                        Text("Wartet auf „\(waitsFor)“").font(.caption).lineLimit(1)
                    }
                    .foregroundStyle(DS.Colors.textSecondary)
                }
            }
            .padding(.vertical, DS.Spacing.vertical)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(DS.Colors.backgroundSecondary)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card))
    }

    private func dueText(_ due: Date) -> String {
        if task.isWindow { return TaskWindow.label(task) }
        let cal = Calendar.current
        let style = Date.FormatStyle(locale: Locale(identifier: "de_DE"))
        let day = cal.isDateInToday(due) ? "Heute" : cal.isDateInTomorrow(due) ? "Morgen"
            : due.formatted(style.weekday(.abbreviated).day().month(.abbreviated))
        return task.dueTimeIncluded ? "\(day), \(due.formatted(style.hour().minute()))" : day
    }

    private func isOverdue(_ date: Date) -> Bool {
        task.status == .open && date < .now && !Calendar.current.isDateInToday(date)
    }
}

#Preview {
    let schema = Schema([DONNATask.self])
    let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: schema, configurations: [config])
    return TaskListView().modelContainer(container)
}
