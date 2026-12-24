import SwiftUI

/// The building blocks every screen shares. New screens use these instead of system styles,
/// so DONNA looks the same everywhere.

/// The one button of DONNA: filled (main action), tinted (second choice) or red.
struct DonnaButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive }
    var kind = Kind.primary
    var fillsWidth = false

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, kind: kind, fillsWidth: fillsWidth)
    }

    private struct Face: View {
        let configuration: Configuration
        let kind: Kind
        let fillsWidth: Bool
        @Environment(\.isEnabled) private var isEnabled

        private var foreground: Color {
            guard isEnabled else { return DS.Colors.textTertiary }
            switch kind {
            case .primary:     return DS.Colors.onAccent
            case .secondary:   return DS.Colors.warmAccent
            case .destructive: return DS.Colors.destructive
            }
        }
        private var background: Color {
            guard isEnabled else { return DS.Colors.backgroundTertiary }
            switch kind {
            case .primary:     return DS.Colors.warmAccent
            case .secondary:   return DS.Colors.warmAccent.opacity(0.15)
            case .destructive: return DS.Colors.destructive.opacity(0.15)
            }
        }

        var body: some View {
            configuration.label
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .foregroundStyle(foreground)
                .frame(maxWidth: fillsWidth ? .infinity : nil)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(background, in: Capsule())
                .contentShape(Capsule())
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}

extension ButtonStyle where Self == DonnaButtonStyle {
    static var donna: DonnaButtonStyle { .init() }
    static func donna(_ kind: DonnaButtonStyle.Kind, fillsWidth: Bool = false) -> DonnaButtonStyle {
        .init(kind: kind, fillsWidth: fillsWidth)
    }
}

/// Small accent heading above a group, in lists, settings and editors.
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

/// A labelled group inside an editor.
struct EditorSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DonnaSectionHeader(title)
            content
        }
    }
}

/// The notes field of every editor.
struct EditorNotesField: View {
    @Binding var text: String

    var body: some View {
        EditorSection("Notizen") {
            TextField("Optional", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(2...8)
                .foregroundStyle(DS.Colors.textPrimary)
                .padding(12)
                .background(DS.Colors.backgroundSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.card))
        }
    }
}

/// What a list shows while there is nothing in it.
struct DonnaEmptyState: View {
    let icon: String
    let title: String
    let text: String
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: DS.Spacing.vertical) {
            Image(systemName: icon).font(.largeTitle).foregroundStyle(DS.Colors.warmAccent)
            Text(title).font(DS.Typography.heading).foregroundStyle(DS.Colors.textPrimary)
            Text(text)
                .font(.callout)
                .foregroundStyle(DS.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            Button(button, action: action).buttonStyle(.donna).padding(.top, 4)
        }
        .padding(DS.Spacing.section)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// Frame of a settings-like page: grouped cards on DONNA's background.
    func donnaForm() -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(DS.Colors.appBackground)
            .tint(DS.Colors.warmAccent)
            .foregroundStyle(DS.Colors.textPrimary)
    }
}

// MARK: - Rows: label left, control right, on the Mac as on the iPhone

struct DonnaToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 12)
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(DS.Colors.warmAccent)
        }
    }
}

struct DonnaDatePickerStyle: DatePickerStyle {
    func makeBody(configuration: Configuration) -> some View {
        // Largest text: when label and picker do not fit side by side, the label goes above.
        ViewThatFits(in: .horizontal) {
            HStack {
                configuration.label.lineLimit(1).fixedSize()
                Spacer(minLength: 12)
                picker(configuration)
            }
            VStack(alignment: .leading, spacing: 6) {
                configuration.label
                picker(configuration)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func picker(_ configuration: Configuration) -> some View {
        DatePicker(selection: configuration.$selection, displayedComponents: configuration.displayedComponents) { configuration.label }
            .labelsHidden()
            .datePickerStyle(.compact)
    }
}

struct StepperRow: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int

    var body: some View {
        HStack {
            Text(label)
            Spacer(minLength: 12)
            Stepper(label, value: $value, in: range, step: step).labelsHidden()
        }
    }
}

extension View {
    /// Headers in plain lists: the Mac insets rows further than headers.
    func donnaListHeader() -> some View {
        #if os(macOS)
        padding(.leading, 18).padding(.vertical, 4)
        #else
        self
        #endif
    }

    func donnaRows() -> some View {
        toggleStyle(DonnaToggleStyle()).datePickerStyle(DonnaDatePickerStyle())
    }
}
