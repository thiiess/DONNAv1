import SwiftUI

/// One answer in the question before deleting or saving.
struct EditorChoice: Identifiable {
    let id = UUID()
    let label: String
    let run: () -> Void
    init(_ label: String, run: @escaping () -> Void) {
        self.label = label
        self.run = run
    }
}

/// Several options, one chosen. Wraps onto a second line when there is no room.
struct ChipRow<Option: Hashable>: View {
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(options, id: \.self) { option in
                ChoiceChip(label: label(option), isOn: selection == option) {
                    withAnimation(DS.animation) { selection = option }
                }
            }
        }
    }
}

/// Places views next to each other and continues on the next line when the row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, arrange(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(width: min(view.sizeThatFits(.unspecified).width, bounds.width), height: nil))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            // Never wider than the row: long labels wrap with large system text.
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (points, widest, y + rowHeight)
    }
}

/// Shared frame of every editor: title, content, optional delete, cancel and save.
struct EditorSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    var saveLabel = "Speichern"
    let canSave: Bool
    /// Called on save; the sheet closes afterwards.
    let onSave: () -> Void
    var deleteLabel: String? = nil
    /// The question before deleting; nil = deleteLabel as a question.
    var deleteQuestion: String? = nil
    var deleteActions: [EditorChoice] = []
    /// Asked before saving, when saving can mean more than one thing (a series).
    var saveQuestion = ""
    var saveChoices: [EditorChoice] = []
    /// Shows „DONNA fragen": closes the editor and opens the chat about this entry.
    var subject: ChatSubject? = nil
    @ViewBuilder let content: Content

    @State private var confirmsDelete = false
    @State private var asksHowToSave = false

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(DS.Typography.subheading)
                .foregroundStyle(DS.Colors.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.section) {
                    content
                    if let subject { AskDonnaButton(subject: subject) { dismiss() } }
                    if let deleteLabel {
                        Button(deleteLabel) { confirmsDelete = true }
                            .buttonStyle(.donna(.destructive, fillsWidth: true))
                            .padding(.top, -12)
                    }
                }
                .padding(.horizontal, DS.Spacing.horizontal)
                .padding(.vertical, DS.Spacing.section)
                .tint(DS.Colors.warmAccent)
                .foregroundStyle(DS.Colors.textPrimary)
                .donnaRows()
            }
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
            Divider()
            HStack {
                Button("Abbrechen") { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(saveLabel) {
                    if saveChoices.isEmpty {
                        onSave()
                        dismiss()
                    } else {
                        asksHowToSave = true
                    }
                }
                .buttonStyle(.donna)
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
            // Largest text: the two buttons stay whole words instead of breaking mid-word.
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.horizontal, DS.Spacing.horizontal)
            .padding(.vertical, 12)
        }
        .background(DS.Colors.backgroundPrimary)
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 440, minHeight: 520, idealHeight: 620)
        #endif
        .confirmationDialog(saveQuestion, isPresented: $asksHowToSave, titleVisibility: .visible) {
            ForEach(saveChoices) { choice in
                Button(choice.label) {
                    choice.run()
                    dismiss()
                }
            }
        }
        .confirmationDialog(deleteQuestion ?? "\(deleteLabel ?? "Löschen")?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            ForEach(deleteActions) { action in
                Button(action.label, role: .destructive) {
                    action.run()
                    dismiss()
                }
            }
        }
    }
}

struct AskDonnaButton: View {
    let subject: ChatSubject
    var before: () -> Void = {}

    var body: some View {
        Button {
            before()
            AppRouter.shared.ask(about: subject)
        } label: {
            Label("DONNA fragen", systemImage: "bubble.left.and.bubble.right")
        }
        .buttonStyle(.donna(.secondary, fillsWidth: true))
    }
}

/// „Mehr Optionen" in every editor: one line under what is needed to save. Closed, it says in
/// plain words what is set („Darf mal ausfallen, 30 Minuten, Bereich Sport"); open, it shows
/// everything else. Editors open it by themselves when something in it differs from the default.
struct EditorMoreOptions<Content: View>: View {
    let summary: String
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.section) {
            Button { withAnimation(DS.animation) { isOpen.toggle() } } label: {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mehr Optionen")
                            .font(.body.weight(.medium))
                            .foregroundStyle(DS.Colors.warmAccent)
                        if !isOpen {
                            Text(summary)
                                .font(.callout)
                                .foregroundStyle(DS.Colors.textSecondary)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .foregroundStyle(DS.Colors.textTertiary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mehr Optionen")
            .accessibilityValue(isOpen ? "geöffnet" : summary)
            if isOpen { content }
        }
    }
}

/// Title line with a divider, used by every editor.
struct EditorTitleField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(.title2.weight(.semibold))
                .foregroundStyle(DS.Colors.textPrimary)
            Rectangle().fill(DS.Colors.separator).frame(height: 1)
        }
    }
}

/// Small selectable pill (dates, weekdays, categories).
struct ChoiceChip: View {
    let label: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .foregroundStyle(isOn ? DS.Colors.onAccent : DS.Colors.warmAccent)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                // R1-13: a full finger's height, also with small text.
                .frame(minHeight: 44)
                .background(isOn ? DS.Colors.warmAccent : DS.Colors.warmAccent.opacity(0.15),
                            in: RoundedRectangle(cornerRadius: DS.Radius.chip))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Round button that settles an entry with one tap — and opens it again with another.
struct CheckCircle: View {
    let isDone: Bool
    var color: Color = DS.Colors.textTertiary
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                // Largest text: the circle stays inside its 44 pt and never runs into the title.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(isDone ? DS.Colors.success : color)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        #if os(iOS)
        .sensoryFeedback(trigger: isDone) { _, done in done ? .impact(weight: .medium) : nil }
        #endif
        .accessibilityLabel(isDone ? "\(label) wieder öffnen" : "\(label) erledigt")
    }
}
