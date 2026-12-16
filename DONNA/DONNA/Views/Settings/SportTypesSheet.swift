import SwiftUI

/// Own sports and what they strain, for the hints about recovery.
struct SportTypesSheet: View {
    @State private var types = CustomSport.all()
    @State private var name = ""
    @State private var load = CustomSport.Load.legs

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        EditorSheet(title: "Eigene Sportarten", canSave: true, onSave: {
            add()
            CustomSport.save(types)
        }) {
            Text("Fußball, Laufen, Gym und andere kennt DONNA schon. Hier trägst du ein, was fehlt oder bei dir anders ist.")
                .font(.callout)
                .foregroundStyle(DS.Colors.textSecondary)
            ForEach(types) { type in
                HStack {
                    Text(type.name).foregroundStyle(DS.Colors.textPrimary)
                    Spacer()
                    Text(type.load.label).foregroundStyle(DS.Colors.textSecondary)
                    Button { types.removeAll { $0.id == type.id } } label: {
                        Image(systemName: "trash").foregroundStyle(DS.Colors.destructive).frame(width: 36, height: 36).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(type.name) entfernen")
                }
            }
            EditorTitleField(prompt: "Neue Sportart", text: $name)
            EditorSection("Beansprucht") { ChipRow(options: CustomSport.Load.allCases, label: \.label, selection: $load) }
            Button("Hinzufügen") { withAnimation(DS.animation) { add() } }
                .buttonStyle(.donna(.secondary))
                .disabled(trimmed.count < 3)
        }
    }

    private func add() {
        guard trimmed.count >= 3 else { return }
        types.removeAll { $0.id == trimmed.lowercased() }
        types.append(CustomSport(name: trimmed, load: load))
        name = ""
    }
}
