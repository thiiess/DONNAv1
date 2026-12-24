import SwiftUI

struct ProposalCard: View {
    let orchestrator: InteractionOrchestrator

    @State private var draft: ProposalDraft?
    /// Which line of a card with several entries is being changed.
    @State private var editingLine: Int?

    var body: some View {
        if orchestrator.phase == .awaitingConsent, let proposal = orchestrator.currentProposal {
            VStack(alignment: .leading, spacing: 12) {
                DonnaSectionHeader(orchestrator.isEditingProposal ? "Vorschlag ändern" : "Vorschlag")
                    .frame(maxWidth: .infinity, alignment: .leading)

                if orchestrator.isEditingProposal, draft != nil {
                    editor
                } else if !orchestrator.batchLines.isEmpty {
                    batch
                } else {
                    Text(proposal)
                        .font(.body)
                        .foregroundStyle(DS.Colors.textPrimary)
                    if let warning = orchestrator.proposalWarning {
                        Label(warning, systemImage: "exclamationmark.circle")
                            .font(.callout)
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    actions
                    if let note = orchestrator.proposalNote {
                        Text(note).font(.callout).foregroundStyle(DS.Colors.textSecondary)
                    }
                }
            }
            .padding(16)
            .background(DS.Colors.backgroundTertiary)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.card)
                    .stroke(DS.Colors.warmAccent.opacity(0.35), lineWidth: 1)
            )
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Several entries (R1-10)

    private var batch: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(proposalHeading).font(.body).foregroundStyle(DS.Colors.textPrimary)
            ForEach(orchestrator.batchLines) { line in
                VStack(alignment: .leading, spacing: 6) {
                    Text(line.text).font(.body).foregroundStyle(DS.Colors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let warning = line.warning {
                        Label(warning, systemImage: "exclamationmark.circle")
                            .font(.callout)
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    HStack(spacing: 16) {
                        if line.canChange {
                            Button("Ändern") {
                                draft = orchestrator.batchDraft(line.id)
                                editingLine = draft == nil ? nil : line.id
                                orchestrator.isEditingProposal = draft != nil
                            }
                        }
                        Button("Entfernen") { orchestrator.removeBatchLine(line.id) }
                    }
                    .buttonStyle(.plain)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(DS.Colors.warmAccent)
                    .frame(minHeight: 44)
                }
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Rectangle().fill(DS.Colors.warmAccent.opacity(0.5)).frame(width: 2) }
            }
            if !orchestrator.batchUnread.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nicht verstanden: " + orchestrator.batchUnread.map { "„\($0)“" }.joined(separator: ", "))
                        .font(.callout)
                        .foregroundStyle(DS.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Schreib es mir gern noch einmal, wenn die Karte erledigt ist.")
                        .font(.caption)
                        .foregroundStyle(DS.Colors.textTertiary)
                }
            }
            FlowLayout(spacing: 8) {
                Button("Bestätigen") { orchestrator.confirm() }.buttonStyle(.donna)
                Button("Ablehnen") { orchestrator.reject() }.buttonStyle(.donna(.secondary))
            }
            if let note = orchestrator.proposalNote {
                Text(note).font(.callout).foregroundStyle(DS.Colors.textSecondary)
            }
        }
    }

    private var proposalHeading: String { orchestrator.currentProposal ?? "" }

    // MARK: - Ja / Ändern / Nein

    private var actions: some View {
        FlowLayout(spacing: 8) {
            Button("Bestätigen") { orchestrator.confirm() }
                .buttonStyle(.donna)
            if let free = orchestrator.freeStart {
                Button("Lieber um \(Self.clock(free))") { orchestrator.useFreeStart() }
                    .buttonStyle(.donna(.secondary))
            }
            if let other = orchestrator.alternative {
                Button(other.label) { orchestrator.useAlternative() }.buttonStyle(.donna(.secondary))
            }
            if orchestrator.makeProposalDraft() != nil {
                Button("Ändern") {
                    draft = orchestrator.makeProposalDraft()
                    orchestrator.isEditingProposal = draft != nil
                }
                .buttonStyle(.donna(.secondary))
            }
            // Saying no is an ordinary answer, not a danger.
            Button("Ablehnen") { orchestrator.reject() }
                .buttonStyle(.donna(.secondary))
        }
    }

    private static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    // MARK: - Inline editor

    @ViewBuilder
    private var editor: some View {
        if let shown = draft {
            // Not Binding($draft): the fields read it once more while the editor closes, and an
            // unwrapped binding crashes as soon as the draft is gone.
            let binding = Binding(get: { draft ?? shown }, set: { draft = $0 })
            VStack(alignment: .leading, spacing: 10) {
                fields(binding)

                Text(binding.wrappedValue.summary)
                    .font(.caption)
                    .foregroundStyle(DS.Colors.textSecondary)

                HStack(spacing: 12) {
                    Button("Übernehmen") {
                        if let line = editingLine {
                            orchestrator.applyBatchEdit(line, binding.wrappedValue)
                            orchestrator.isEditingProposal = false
                            editingLine = nil
                            draft = nil
                        } else {
                            orchestrator.applyProposalEdit(binding.wrappedValue)
                        }
                    }
                    .buttonStyle(.donna)
                    .disabled(binding.wrappedValue.rhythm == .custom && binding.wrappedValue.days.isEmpty)

                    Button("Abbrechen") {
                        orchestrator.isEditingProposal = false
                        editingLine = nil
                        draft = nil
                    }
                    .buttonStyle(.donna(.secondary))
                }
            }
            .tint(DS.Colors.warmAccent)
            .donnaRows()
        }
    }

    @ViewBuilder
    private func fields(_ d: Binding<ProposalDraft>) -> some View {
        switch d.wrappedValue.kind {
        case .event:
            titleField(d)
            DatePicker("Tag", selection: d.date, displayedComponents: .date)
            if !d.wrappedValue.isWholeDay {
                DatePicker("Von", selection: d.start, displayedComponents: .hourAndMinute)
                DatePicker("Bis", selection: d.end, displayedComponents: .hourAndMinute)
                StepperRow(label: d.wrappedValue.prepMinutes == 0 ? "Keine Vorbereitung davor" : "Vorbereitung davor: \(d.wrappedValue.prepMinutes) Min",
                           value: d.prepMinutes, range: 0...120, step: 15)
            }
            PlaceField(place: d.place, showsMaps: false)
        case .task:
            titleField(d)
            Toggle("Datum", isOn: d.hasDate)
            if d.wrappedValue.hasDate {
                DatePicker("Tag", selection: d.date, displayedComponents: .date)
                Toggle("Uhrzeit", isOn: d.hasTime)
                if d.wrappedValue.hasTime {
                    DatePicker("Um", selection: d.start, displayedComponents: .hourAndMinute)
                }
            }
        case .routine:
            titleField(d)
            rhythm(d)
            timeAndDuration(d)
        case .routineUpdate:
            rhythm(d)
            timeAndDuration(d)
        case .sleep:
            DatePicker("Schlafen ab", selection: d.start, displayedComponents: .hourAndMinute)
            DatePicker("Aufstehen um", selection: d.end, displayedComponents: .hourAndMinute)
        }
    }

    private func titleField(_ d: Binding<ProposalDraft>) -> some View {
        EditorTitleField(prompt: "Titel", text: d.title)
    }

    @ViewBuilder
    private func rhythm(_ d: Binding<ProposalDraft>) -> some View {
        if d.wrappedValue.rhythm != nil {
            ChipRow(options: ProposalDraft.Rhythm.allCases, label: \.rawValue, selection: Binding(get: { d.wrappedValue.rhythm ?? .daily }, set: { d.wrappedValue.rhythm = $0 }))
            if d.wrappedValue.rhythm == .everyOther {
                DatePicker("Ab", selection: Binding(get: { d.wrappedValue.startDate ?? .now }, set: { d.wrappedValue.startDate = $0 }), displayedComponents: .date)
            }
            if d.wrappedValue.rhythm == .custom {
                FlowLayout(spacing: 6) {
                    ForEach(Routine.weekdayOrder, id: \.self) { day in
                        ChoiceChip(label: Routine.weekdayShort[day] ?? "", isOn: d.wrappedValue.days.contains(day)) {
                            if d.wrappedValue.days.contains(day) { d.wrappedValue.days.remove(day) } else { d.wrappedValue.days.insert(day) }
                        }
                    }
                }
            }
            Toggle("Uhrzeit am Vortag klären", isOn: d.isFlexible)
        }
    }

    private func timeAndDuration(_ d: Binding<ProposalDraft>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !d.wrappedValue.isFlexible { DatePicker("Um", selection: d.start, displayedComponents: .hourAndMinute) }
            StepperRow(label: "Dauer: \(d.wrappedValue.durationMinutes) Min", value: d.durationMinutes, range: 5...480, step: 5)
        }
    }
}
