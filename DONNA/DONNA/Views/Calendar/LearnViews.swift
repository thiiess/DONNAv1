import SwiftUI

/// Breaks inside a learning block: taken ones filled, suggested ones dashed.
struct LearnBands: View {
    let session: LearnSession
    let width: CGFloat
    let yOffset: (Date) -> CGFloat
    let onTap: () -> Void

    private struct Band: Identifiable { let id: Int; let start: Date; let end: Date; let label: String; let isTaken: Bool }

    private func bands(_ now: Date) -> [Band] {
        let taken = session.pauses.map { ($0.start, min($0.end ?? max(now, $0.start.addingTimeInterval(60)), session.end), true) }
        let ahead = session.breaks.filter { $0 > now }.map { ($0, $0.addingTimeInterval(LearnSession.pauseLength), false) }
        return (taken + ahead).enumerated().map { index, band in
            Band(id: index, start: band.0, end: band.1, label: band.2 ? "Pause \(DayPlan.clock(band.0))" : "Pause um \(DayPlan.clock(band.0))?", isTaken: band.2)
        }
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            ZStack(alignment: .topLeading) {
                ForEach(bands(context.date)) { band in
                    HStack(spacing: 5) {
                        Image(systemName: band.isTaken ? "cup.and.saucer" : "lightbulb")
                        Text(band.label).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                    }
                    .font(.caption2)
                    .foregroundStyle(DS.Colors.warmAccent)
                    .padding(.horizontal, 8)
                    .frame(width: max(0, width - 3), height: max(20, yOffset(band.end) - yOffset(band.start)))
                    .background(DS.Colors.warmAccent.opacity(band.isTaken ? 0.22 : 0.08))
                    .overlay {
                        if !band.isTaken {
                            VStack { line; Spacer(minLength: 0); line }
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onTap)
                    .offset(x: 3, y: yOffset(band.start))
                    .accessibilityAddTraits(.isButton)
                }
            }
        }
    }

    private var line: some View {
        Line().stroke(DS.Colors.warmAccent.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [4, 3])).frame(height: 1)
    }
    private struct Line: Shape {
        func path(in rect: CGRect) -> Path { Path { $0.move(to: CGPoint(x: 0, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) } }
    }
}

/// „Lernen läuft" with the one button that matters. Today's calendar and „Routinen".
struct LearnBar: View {
    private var board: LearnBoard { .shared }

    var body: some View {
        TimelineView(.everyMinute) { context in
            if let session = board.running(at: context.date) {
                HStack(spacing: 10) {
                    Image(systemName: session.isPaused ? "cup.and.saucer.fill" : "book.fill").foregroundStyle(DS.Colors.warmAccent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.title).font(.callout.weight(.medium)).foregroundStyle(DS.Colors.textPrimary).lineLimit(1)
                        Text(Self.status(session, at: context.date)).font(.caption).foregroundStyle(DS.Colors.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Button { board.apply(.finish, to: session.id) } label: { Image(systemName: "checkmark") }
                        .buttonStyle(.donna(.secondary)).accessibilityLabel("Fertig für heute").help("Fertig für heute")
                    Button(session.isPaused ? "Weiter" : "Pause") { board.apply(session.isPaused ? .resume : .pause, to: session.id) }.buttonStyle(.donna)
                }
                .padding(12)
                .background(DS.Colors.backgroundTertiary, in: RoundedRectangle(cornerRadius: DS.Radius.card))
                .padding(.horizontal, DS.Spacing.horizontal)
                .padding(.vertical, 6)
            }
        }
    }

    static func status(_ s: LearnSession, at now: Date) -> String {
        if s.isPaused { return "Pause seit \(DayPlan.clock(s.pauses.last!.start))" + (s.pauseUntil.map { $0 > now ? ", bis etwa \(DayPlan.clock($0))" : "" } ?? "") }
        if let next = s.breaks.first { return next > now ? "Nächste Pause um \(DayPlan.clock(next))" : "Zeit für eine Pause" }
        return "Bis \(DayPlan.clock(s.end)) Uhr"
    }
}

/// Behind a tap on a break.
struct LearnSheet: View {
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    private var board: LearnBoard { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let session = board.session(id) {
                Label("Pausen bei „\(session.title)“", systemImage: "lightbulb").font(.callout.weight(.medium)).foregroundStyle(DS.Colors.warmAccent)
                Text("Eine Pause nach etwa 90 Minuten hilft, sich mehr zu merken. Machst du früher eine, zähle ich ab da neu.")
                    .foregroundStyle(DS.Colors.textPrimary)
                if session.isRunning(at: .now) {
                    Text(LearnBar.status(session, at: .now)).font(.callout).foregroundStyle(DS.Colors.textSecondary)
                    Button(session.isPaused ? "Weiter lernen" : "Jetzt Pause machen") {
                        board.apply(session.isPaused ? .resume : .pause, to: id)
                        dismiss()
                    }
                    .buttonStyle(.donna(.primary, fillsWidth: true))
                    Button("Fertig für heute") {
                        board.apply(.finish, to: id)
                        dismiss()
                    }
                    .buttonStyle(.donna(.secondary, fillsWidth: true))
                }
                Toggle("An Pausen erinnern", isOn: Binding(get: { !session.isQuiet }, set: { board.apply(.quiet(!$0), to: id) })).tint(DS.Colors.warmAccent)
            }
            Spacer(minLength: 0)
            Button("Schließen") { dismiss() }.buttonStyle(.donna(.secondary, fillsWidth: true)).keyboardShortcut(.cancelAction)
        }
        .padding(DS.Spacing.section)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Colors.backgroundPrimary)
        #if os(macOS)
        .frame(width: 420, height: 390)
        #else
        .presentationDetents([.height(420), .large])
        #endif
    }
}
