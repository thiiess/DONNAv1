import SwiftUI
import SwiftData

struct RoutineDetailView: View {
    let routine: Routine

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var isEditing = false
    @State private var confirmsDelete = false

    /// The last settled or past days — no future list and no streak (Fundament).
    private var history: [RoutineOccurrence] {
        let today = Calendar.current.startOfDay(for: .now)
        return Array(routine.occurrences
            .filter { $0.scheduledDate < today || $0.status != .scheduled }
            .sorted { $0.scheduledDate > $1.scheduledDate }
            .prefix(14))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.section) {
                VStack(spacing: 0) {
                    row("Rhythmus", "repeat", routine.frequencyLabel)
                    divider
                    row("Uhrzeit", "clock", routine.preferredTimeOfDay?.formatted(
                        Date.FormatStyle(locale: Locale(identifier: "de_DE")).hour().minute()) ?? "Ohne feste Uhrzeit")
                    divider
                    row("Dauer", "timer", "\(routine.durationMinutes) Minuten")
                    divider
                    row("Bereich", routine.category.icon, routine.category.label)
                }
                .background(DS.Colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.card))

                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Routine ist aktiv", isOn: Binding(
                        get: { routine.isActive },
                        set: { _ = CommandHandler(modelContext: modelContext).execute(.setRoutineActive(id: routine.id, active: $0)) }
                    ))
                    .tint(DS.Colors.warmAccent)
                    Text("Pausieren, zum Beispiel in der Prüfungszeit. Was du geschafft hast, bleibt erhalten.")
                        .font(.caption)
                        .foregroundStyle(DS.Colors.textTertiary)
                }
                .padding(DS.Spacing.horizontal)
                .background(DS.Colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.card))

                AskDonnaButton(subject: ChatSubject(kind: .routine, id: routine.id, title: routine.title))

                if !history.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Zuletzt").font(.caption).foregroundStyle(DS.Colors.textTertiary)
                        VStack(spacing: 0) {
                            ForEach(history) { occ in
                                historyRow(occ)
                                if occ.id != history.last?.id { divider }
                            }
                        }
                        .background(DS.Colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.card))
                    }
                }

                Button("Routine löschen") { confirmsDelete = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(DS.Colors.destructive)
                    .frame(maxWidth: .infinity)
            }
            .foregroundStyle(DS.Colors.textPrimary)
            .padding(DS.Spacing.horizontal)
        }
        .background(DS.Colors.appBackground)
        .donnaTitle(routine.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Bearbeiten") { isEditing = true }
            }
        }
        .sheet(isPresented: $isEditing) { RoutineEditorSheet(routine: routine) }
        .confirmationDialog("„\(routine.title)“ löschen?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                let id = routine.id
                dismiss()
                _ = CommandHandler(modelContext: modelContext).execute(.deleteRoutine(id: id))
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(DS.Colors.separator).frame(height: 1).padding(.leading, DS.Spacing.horizontal)
    }

    private func row(_ label: String, _ icon: String, _ value: String) -> some View {
        HStack {
            Image(systemName: icon).frame(width: 24).foregroundStyle(DS.Colors.warmAccent)
            Text(label)
            Spacer()
            Text(value).foregroundStyle(DS.Colors.textSecondary)
        }
        .padding(.horizontal, DS.Spacing.horizontal)
        .padding(.vertical, 12)
    }

    private func historyRow(_ occ: RoutineOccurrence) -> some View {
        HStack(spacing: 4) {
            CheckCircle(isDone: occ.status == .completed, label: routine.title) {
                _ = CommandHandler(modelContext: modelContext).execute(
                    occ.status == .completed ? .reopenOccurrence(id: occ.id) : .completeOccurrence(id: occ.id))
            }
            Text(occ.scheduledDate, format: .dateTime.weekday(.wide).day().month(.wide))
            Spacer()
            Text(occ.status == .completed ? "Erledigt" : occ.status == .skipped ? "Ausgelassen" : "Offen")
                .font(.caption)
                .foregroundStyle(DS.Colors.textTertiary)
        }
        .padding(.trailing, DS.Spacing.horizontal)
        .padding(.leading, 4)
    }
}
