import SwiftData
import SwiftUI

/// The sky with a find in it, and a slider that fills the week with stars: how it will look
/// before deciding. Nothing is stored until a button is tapped.
struct SkyPlaceView: View {
    let find: SkyFind
    let done: () -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var snapshot = SkySnapshot()
    @State private var finds: [SkyFind] = []
    @State private var layout = SkyLayout()
    @State private var place: SkyLayout.Place = .left
    @State private var stars = 0.0
    @State private var isReady = false

    private var isPlaced: Bool { layout.place(of: find) != nil }
    private var places: [SkyLayout.Place] { SkyLayout.places(for: find.kind) }
    private func other(at place: SkyLayout.Place) -> SkyFind? { layout.find(at: place, in: finds).flatMap { $0.week == find.week ? nil : $0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion)) { context in
                SkyView(sky: Sky(snapshot: preview, at: Self.evening), accent: DS.Colors.warmAccent,
                        time: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000))
            }
            .background { SkyBackground(accent: DS.Colors.warmAccent, background: DS.Colors.backgroundPrimary) }
            .frame(minHeight: 220, maxHeight: 340)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card))
            .accessibilityLabel("Vorschau deines Himmels mit \(find.kind.title)")

            HStack(spacing: 10) {
                Image(systemName: "star").foregroundStyle(DS.Colors.textTertiary)
                Slider(value: $stars, in: 0...Double(Self.full)) { Text("Sterne in der Woche") }.labelsHidden().tint(DS.Colors.warmAccent)
                Image(systemName: "star.fill").foregroundStyle(DS.Colors.warmAccent)
            }
            Text("Zieh am Regler: So füllt sich der Himmel mit deinen Routinen.").font(.caption).foregroundStyle(DS.Colors.textSecondary)

            if places.count > 1, places.first != .hillOne || places.allSatisfy({ other(at: $0) != nil }) {
                FlowLayout(spacing: 8) {
                    ForEach(places, id: \.self) { option in
                        ChoiceChip(label: label(option), isOn: place == option) { place = option }
                    }
                }
            }
            if let there = other(at: place) {
                Text(isPlaced ? "Tauscht den Platz mit „\(there.kind.title)“." : "Kommt an die Stelle von „\(there.kind.title)“. Dieser Fund bleibt in deiner Sammlung.").font(.caption).foregroundStyle(DS.Colors.textSecondary)
            }

            Button(isPlaced ? "So übernehmen" : "An den Himmel") { save { $0.set(find, at: place) } }.buttonStyle(.donna(.primary, fillsWidth: true))
            Button(isPlaced ? "Vom Himmel nehmen" : "Nur in die Sammlung") { save { $0.remove(find) } }.buttonStyle(.donna(.secondary, fillsWidth: true))
        }
        .sensoryFeedback(.selection, trigger: place)
        .onAppear(perform: load)
        .task { await fill() }
    }

    private func label(_ option: SkyLayout.Place) -> String {
        if option == .hillOne || option == .hillTwo { return "Statt \(other(at: option)?.kind.title ?? "")" }
        return option.title
    }

    private func load() {
        finds = SkyReward.finds(modelContext: modelContext)
        layout = SkyReward.layout(modelContext: modelContext)
        place = layout.suggestion(for: find, finds: finds)
        snapshot = WidgetBridge.makeSnapshot(modelContext: modelContext, previous: TestEnvironment.isIsolated ? nil : SkySnapshot.load(), now: .now)
        stars = min(Double(Self.full), Double(real.count))
        isReady = true
    }

    /// Once by itself, then the slider belongs to the user.
    private func fill() async {
        guard !reduceMotion else { stars = Double(Self.full) / 2; return }
        try? await Swift.Task.sleep(for: .seconds(0.8))
        while !Swift.Task.isCancelled, stars < Double(Self.full) {
            let before = stars
            try? await Swift.Task.sleep(for: .seconds(0.11))
            guard stars == before else { return }
            stars = min(Double(Self.full), stars + 1)
        }
    }

    private func save(_ change: (inout SkyLayout) -> Void) {
        var new = layout
        change(&new)
        SkyReward.save(new, modelContext: modelContext)
        done()
    }

    // MARK: Preview

    private static let full = 18
    private static var evening: Date { Calendar.current.date(bySettingHour: 23, minute: 59, second: 0, of: .now) ?? .now }
    private var real: [Date] {
        let from = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: .now)) ?? .now
        return snapshot.recent.filter { $0 >= from }
    }

    /// Own stars first, then made-up ones spread over the week.
    private var preview: SkySnapshot {
        var sky = snapshot
        var planned = layout
        planned.set(find, at: place)
        sky.finds = planned.shown(finds)
        let count = Int(stars.rounded())
        let start = Calendar.current.startOfDay(for: .now)
        let extra = (0..<Self.full).map { i in start.addingTimeInterval(Double(-((i * 3) % 7)) * 86_400 + Double(7 + (i * 5) % 15) * 3600 + Double(i * 61)) }
        sky.recent = Array((real + extra).prefix(count)).sorted()
        sky.light = Double(count) / Double(Self.full)
        return sky
    }
}

/// From the collection: what it is, and whether it stands in the sky.
struct SkyFindSheet: View {
    let find: SkyFind
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(find.kind.title).font(.system(.title, design: .serif).weight(.semibold)).foregroundStyle(DS.Colors.textPrimary)
                    Spacer()
                    Text(find.kind.rarity.title).font(.caption.weight(.semibold)).foregroundStyle(Color(skyHex: find.kind.rarity.hex))
                }
                Text(find.kind.fact).font(.callout).foregroundStyle(DS.Colors.textSecondary)
                SkyPlaceView(find: find) { dismiss() }
                Button("Schließen") { dismiss() }.buttonStyle(.plain).foregroundStyle(DS.Colors.textSecondary).frame(maxWidth: .infinity).keyboardShortcut(.cancelAction)
            }
            .padding(DS.Spacing.section)
        }
        .background(DS.Colors.backgroundPrimary)
        #if os(macOS)
        .frame(width: 480, height: 700)
        #endif
    }
}

/// The finds by theme, one picture each; every find has its fixed place. What is still to be
/// discovered is a blurred silhouette without a name.
struct SkyCollection: View {
    let finds: [SkyFind]
    let onOpen: (SkyFind) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(SkyFind.Theme.allCases, id: \.self) { theme in
                    page(theme).containerRelativeFrame(.horizontal) { width, _ in width * 0.92 }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }

    private func page(_ theme: SkyFind.Theme) -> some View {
        let kinds = SkyFind.Kind.allCases.filter { $0.theme == theme }
        let left = kinds.filter { kind in !finds.contains { $0.kind == kind } }.count
        let columns = 4, rows = (kinds.count + columns - 1) / columns
        return VStack(alignment: .leading, spacing: 8) {
            Text(theme.title).font(.callout.weight(.medium)).foregroundStyle(DS.Colors.textPrimary)
            GeometryReader { geo in
                let cell = CGSize(width: geo.size.width / Double(columns), height: geo.size.height / Double(rows))
                ZStack(alignment: .topLeading) {
                    Canvas { context, size in
                        for i in 0..<70 {
                            var random = SeededRandom(seed: UInt64(i * 13 + theme.title.count * 101))
                            let c = CGPoint(x: random.next() * size.width, y: random.next() * size.height)
                            context.fill(SkyArt.disc(c, 0.5 + random.next()), with: .color(.white.opacity(0.15 + 0.35 * random.next())))
                        }
                    }
                    ForEach(Array(kinds.enumerated()), id: \.element) { index, kind in
                        var random = SeededRandom(seed: UInt64(index * 7 + 5))
                        let shift = (random.next() - 0.5) * cell.width * 0.08
                        Group {
                            if let find = finds.first(where: { $0.kind == kind }) {
                                Button { onOpen(find) } label: {
                                    VStack(spacing: 0) {
                                        SkyFindView(find: find, accent: DS.Colors.warmAccent).accessibilityHidden(true)
                                        Text(kind.title).font(.caption2).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.6)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            } else {
                                Color(skyHex: "#5A6A94").opacity(0.55)
                                    .mask { SkyFindView(find: SkyFind(week: "", kind: kind, seed: index)) }
                                    .blur(radius: 3.5)
                                    .padding(.bottom, 12)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(width: cell.width - 4, height: cell.height - 4)
                        .position(x: (Double(index % columns) + 0.5) * cell.width + shift, y: (Double(index / columns) + 0.5) * cell.height)
                    }
                }
            }
            .frame(height: Double(rows) * 88)
            .background(LinearGradient(colors: [Color(skyHex: "#070A16"), Color(skyHex: "#10152A")], startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card))
            Text(left == 0 ? "Alle gefunden." : "Noch \(left) zu entdecken.").font(.caption).foregroundStyle(DS.Colors.textSecondary)
        }
    }
}
