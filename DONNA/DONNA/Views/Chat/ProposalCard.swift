import SwiftUI

struct ProposalCard: View {
    let orchestrator: InteractionOrchestrator

    @State private var draft: ProposalDraft?

    var body: some View {
        if orchestrator.phase == .awaitingConsent, let proposal = orchestrator.currentProposal {
            VStack(alignment: .leading, spacing: 12) {
                DonnaSectionHeader(orchestrator.isEditingProposal ? "Vorschlag ändern" : "Vorschlag")
                    .frame(maxWidth: .infinity, alignment: .leading)

                if orchestrator.isEditingProposal, draft != nil {
                    editor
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

    // MARK: - Ja / Ändern / Nein

    private var actions: some View {
        FlowLayout(spacing: 8) {
            Button("Bestätigen") { orchestrator.confirm() }
                .buttonStyle(.donna)
            if let free = orchestrator.freeAlternative, orchestrator.proposalWarning != nil {
                Button("Lieber um \(Self.clock(free.start))") { orchestrator.applyProposalEdit(free) }
                    .buttonStyle(.donna(.secondary))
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
        if let binding = Binding($draft) {
            VStack(alignment: .leading, spacing: 10) {
                fields(binding)

                Text(binding.wrappedValue.summary)
                    .font(.caption)
                    .foregroundStyle(DS.Colors.textSecondary)

                HStack(spacing: 12) {
                    Button("Übernehmen") {
                        orchestrator.applyProposalEdit(binding.wrappedValue)
                    }
                    .buttonStyle(.donna)

                    Button("Abbrechen") {
                        orchestrator.isEditingProposal = false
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
            Toggle("Uhrzeit am Vortag klären", isOn: d.isFlexible)
            timeAndDuration(d)
        case .routineUpdate:
            timeAndDuration(d)
        case .sleep:
            DatePicker("Schlafen ab", selection: d.start, displayedComponents: .hourAndMinute)
            DatePicker("Aufstehen um", selection: d.end, displayedComponents: .hourAndMinute)
        }
    }

    private func titleField(_ d: Binding<ProposalDraft>) -> some View {
        EditorTitleField(prompt: "Titel", text: d.title)
    }

    private func timeAndDuration(_ d: Binding<ProposalDraft>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !d.wrappedValue.isFlexible { DatePicker("Um", selection: d.start, displayedComponents: .hourAndMinute) }
            StepperRow(label: "Dauer: \(d.wrappedValue.durationMinutes) Min", value: d.durationMinutes, range: 5...480, step: 5)
        }
    }
}
