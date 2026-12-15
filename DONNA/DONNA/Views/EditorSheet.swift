import SwiftUI

/// Shared frame of every editor: title, content, optional delete, cancel and save.
struct EditorSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    var saveLabel = "Speichern"
    let canSave: Bool
    /// Called on save; the sheet closes afterwards.
    let onSave: () -> Void
    var deleteLabel: String? = nil
    var onDelete: () -> Void = {}
    /// Shows „DONNA fragen": closes the editor and opens the chat about this entry.
    var subject: ChatSubject? = nil
    @ViewBuilder let content: Content

    @State private var confirmsDelete = false

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DS.Colors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.section) {
                    content
                    if let subject { AskDonnaButton(subject: subject) { dismiss() } }
                    if let deleteLabel {
                        Button(deleteLabel) { confirmsDelete = true }
                            .buttonStyle(.plain)
                            .foregroundStyle(DS.Colors.destructive)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, DS.Spacing.horizontal)
                .padding(.vertical, DS.Spacing.section)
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
                Button {
                    onSave()
                    dismiss()
                } label: {
                    Text(saveLabel).foregroundStyle(canSave ? DS.Colors.onAccent : DS.Colors.textTertiary)
                }
                .buttonStyle(.borderedProminent)
                .tint(DS.Colors.warmAccent)
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, DS.Spacing.horizontal)
            .padding(.vertical, 12)
        }
        .background(DS.Colors.backgroundPrimary)
        #if os(macOS)
        .frame(minWidth: 420, idealWidth: 440, minHeight: 480, idealHeight: 560)
        #endif
        .confirmationDialog("\(deleteLabel ?? "Löschen")?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                onDelete()
                dismiss()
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
                .font(.callout.weight(.medium))
                .foregroundStyle(DS.Colors.warmAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(DS.Colors.warmAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: DS.Radius.card))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                .foregroundStyle(isDone ? DS.Colors.success : color)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isDone ? "\(label) wieder öffnen" : "\(label) erledigt")
    }
}
