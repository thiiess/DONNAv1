import SwiftUI
import SwiftData

/// Small banner that appears after every undoable action ("Termin gelöscht · Rückgängig")
/// and briefly confirms a performed undo. It only *triggers* the undo — the restore runs
/// through CommandHandler like every other mutation.
struct UndoToastView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var visible = false
    @State private var errorText: String?
    /// iPhone: shaking brings the banner back while there is something to undo.
    @State private var shakes = 0
    @State private var shownShakes = 0

    private var undo: DONNAUndoManager { DONNAUndoManager.shared }

    var body: some View {
        Group {
            if visible, let text = currentText {
                HStack(spacing: 12) {
                    Image(systemName: undo.canUndo ? "arrow.uturn.backward.circle" : "checkmark.circle")
                        .foregroundStyle(DS.Colors.warmAccent)
                    Text(text)
                        .font(.callout)
                        .foregroundStyle(DS.Colors.textPrimary)
                        .lineLimit(2)
                    if undo.canUndo {
                        Button("Rückgängig", action: performUndo)
                            .buttonStyle(.plain)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(DS.Colors.warmAccent)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(DS.Colors.backgroundSecondary, in: Capsule())
                .overlay(Capsule().stroke(DS.Colors.warmAccent.opacity(0.3), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(DS.animation, value: visible)
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: .donnaDeviceShaken)) { _ in
            if undo.canUndo { shakes += 1 }
        }
        #endif
        .task(id: undo.revision * 10_000 + shakes) {
            // Each action is announced once, not again after every tab switch; a shake shows it again.
            guard undo.revision > undo.announcedRevision || shakes > shownShakes else { return }
            undo.announcedRevision = undo.revision
            shownShakes = shakes
            errorText = nil
            visible = true
            // Long enough to react to an action, short for the "rückgängig gemacht" confirmation.
            let seconds: Double = undo.canUndo ? 8 : 2.5
            try? await Swift.Task.sleep(for: .seconds(seconds))
            visible = false
        }
    }

    private var currentText: String? {
        if let errorText { return errorText }
        if let label = undo.actionLabel, undo.canUndo { return label }
        if let undone = undo.lastUndoneLabel { return "Rückgängig gemacht: \(undone)" }
        return nil
    }

    private func performUndo() {
        let result = CommandHandler(modelContext: modelContext).execute(.undo)
        if case .failure(let error) = result {
            errorText = error.localizedDescription
        }
    }
}

#if os(iOS)
import UIKit

extension Notification.Name {
    static let donnaDeviceShaken = Notification.Name("donnaDeviceShaken")
}

/// iOS „Schütteln zum Widerrufen": the system gesture, without a menu or a setting of our own.
/// The banner's button stays the consent; shaking only shows it again.
extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: .donnaDeviceShaken, object: nil) }
        super.motionEnded(motion, with: event)
    }
}
#endif
