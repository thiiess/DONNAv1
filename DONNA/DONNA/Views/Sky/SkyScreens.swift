import SwiftData
import SwiftUI

/// „Deine Woche am Himmel": the stars of a week are ready to be gathered.
struct WeekFindCard: View {
    @Query private var occurrences: [RoutineOccurrence]
    @Query private var preferences: [Preference]
    @State private var opened: SkyReward.Waiting?

    private var waiting: SkyReward.Waiting? {
        SkyReward.state(occurrences: occurrences, preferences: preferences, now: Self.now).waiting
    }
    private static var now: Date {
        #if DEBUG
        // A Sunday evening for pictures.
        if TestEnvironment.isDemo, UserDefaults.standard.bool(forKey: "donna_find") { return Date().addingTimeInterval(7 * 86_400) }
        #endif
        return Date()
    }

    var body: some View {
        // The sheet hangs on a view that stays when the card goes.
        ZStack {
            if let waiting {
                Button { opened = waiting } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles").font(.title3).foregroundStyle(DS.Colors.warmAccent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Etwas Neues für deinen Himmel").font(.callout.weight(.medium)).foregroundStyle(DS.Colors.textPrimary)
                            Text("Aus \(waiting.stars.count) Sternen gewachsen. Es wartet, bis du magst.").font(.caption).foregroundStyle(DS.Colors.textSecondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(DS.Colors.textTertiary)
                    }
                    .padding(14)
                    .background(DS.Colors.backgroundTertiary, in: RoundedRectangle(cornerRadius: DS.Radius.card))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.card).stroke(DS.Colors.warmAccent.opacity(0.35), lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, DS.Spacing.horizontal)
                .padding(.vertical, 6)
            }
        }
        #if os(iOS)
        .fullScreenCover(item: $opened) { WeekFindScreen(waiting: $0) }
        #else
        .sheet(item: $opened) { WeekFindScreen(waiting: $0).frame(width: 480, height: 640) }
        #endif
    }
}

/// The stars appear, gather in the middle and become the find of the week.
struct WeekFindScreen: View {
    let waiting: SkyReward.Waiting
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Stage { case stars, gathering, light, find }
    @State private var stage: Stage = .stars
    @State private var shown = 0
    @State private var find: SkyFind?
    @State private var failed = false

    private var stars: [Date] { Array(waiting.stars.suffix(40)) }
    private var glow: Color { Color(skyHex: (stage == .light || stage == .find ? find?.kind.rarity : nil)?.hex ?? DONNATheme.current.accentHex) }

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.40)
            ZStack {
                SkyBackground(accent: DS.Colors.warmAccent, background: DS.Colors.backgroundPrimary)
                // The light behind it all takes on the colour of what is coming.
                Circle().fill(RadialGradient(colors: [glow.opacity(0.75), glow.opacity(0)], center: .center, startRadius: 0, endRadius: 170))
                    .frame(width: 340, height: 340)
                    .scaleEffect(stage == .stars ? 0.1 : stage == .gathering ? 0.45 : stage == .light ? 1.5 : 1)
                    .opacity(stage == .stars ? 0 : stage == .find ? 0.45 : 1)
                    .position(center)
                ForEach(Array(stars.enumerated()), id: \.offset) { index, moment in
                    WeekStar(moment: moment)
                        .scaleEffect(index < shown ? (stage == .stars ? 1 : 0.35) : 0.01)
                        .opacity(index < shown && (stage == .stars || stage == .gathering) ? 1 : 0)
                        .position(stage == .stars ? spot(index, in: geo.size) : center)
                        .animation(reduceMotion ? nil : .easeIn(duration: 0.75).delay(Double(index) * 0.5 / Double(max(stars.count, 1))), value: stage)
                }
                if let find, stage == .find {
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
                        SkyFindView(find: find, accent: DS.Colors.warmAccent, time: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000))
                    }
                    .frame(width: find.kind.isBackdrop ? geo.size.width : 320, height: 320)
                    .position(center)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.2).combined(with: .opacity))
                }
                VStack(spacing: 12) {
                    Spacer()
                    caption
                }
                .padding(DS.Spacing.section)
                .padding(.bottom, 20)
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundStyle(.white.opacity(0.7)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Schließen")
            .padding(8)
        }
        .sensoryFeedback(trigger: stage) { _, new in new == .find ? .success : new == .gathering ? .impact(weight: .light) : nil }
        .task { await appear() }
    }

    @ViewBuilder
    private var caption: some View {
        if let find, stage == .find {
            Text(find.kind.rarity.title)
                .font(.caption.weight(.semibold)).foregroundStyle(.black).padding(.horizontal, 12).padding(.vertical, 5)
                .background(Color(skyHex: find.kind.rarity.hex), in: Capsule())
            Text(find.kind.title).font(.system(.largeTitle, design: .serif).weight(.semibold)).foregroundStyle(.white)
            Text(find.kind.fact).font(.callout).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
            Button("An den Himmel setzen") { dismiss() }.buttonStyle(.donna(.primary, fillsWidth: true)).padding(.top, 10)
        } else if stage == .stars {
            Text("\(waiting.stars.count) Sterne").font(.system(.largeTitle, design: .serif).weight(.semibold)).foregroundStyle(.white)
            Text(failed ? "Das hat gerade nicht geklappt. Die Sterne bleiben, versuch es später noch einmal." : "So oft hast du angefangen. Daraus wird etwas, das bleibt.")
                .font(.callout).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
            Button("Einsammeln") { Swift.Task { await gather() } }.buttonStyle(.donna(.primary, fillsWidth: true)).padding(.top, 10)
        }
    }

    private func spot(_ index: Int, in size: CGSize) -> CGPoint {
        // Sunflower pattern: even for three stars as for forty.
        let angle = Double(index) * 2.39996
        let radius = sqrt((Double(index) + 0.6) / Double(max(stars.count, 6)))
        return CGPoint(x: size.width / 2 + cos(angle) * radius * size.width * 0.40, y: size.height * 0.38 + sin(angle) * radius * min(size.height * 0.26, size.width * 0.55))
    }

    private func appear() async {
        for index in stars.indices {
            if !reduceMotion { try? await Swift.Task.sleep(for: .seconds(min(0.14, 1.8 / Double(stars.count)))) }
            withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.45)) { shown = index + 1 }
        }
    }

    private func gather() async {
        guard stage == .stars else { return }
        guard let found = SkyReward.open(waiting, modelContext: modelContext) else { failed = true; return }
        shown = stars.count
        find = found
        if !reduceMotion {
            withAnimation(.easeInOut(duration: 1.1)) { stage = .gathering }
            try? await Swift.Task.sleep(for: .seconds(1.35))
            // The rarer, the longer the light holds.
            withAnimation(.easeInOut(duration: 0.9)) { stage = .light }
            try? await Swift.Task.sleep(for: .seconds(0.8 + 0.35 * Double(found.kind.rarity.rawValue)))
        }
        withAnimation(reduceMotion ? .easeInOut : .spring(duration: 0.8, bounce: 0.35)) { stage = .find }
    }
}

private struct WeekStar: View {
    let moment: Date
    var body: some View {
        Canvas { context, size in
            SkyArt.star(context, at: CGPoint(x: size.width / 2, y: size.height / 2), radius: 6, seed: Sky.seed(moment), brush: .init(accent: DS.Colors.warmAccent))
        }
        .frame(width: 64, height: 64)
        .accessibilityHidden(true)
    }
}

/// The whole sky, slightly moving, and everything found so far.
struct SkyScreen: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var snapshot = SkySnapshot()
    @State private var selected: SkyFind?
    @State private var state: SkyReward.State?

    private var finds: [SkyFind] { (snapshot.finds ?? []).sorted { ($1.kind.rarity, $1.week) < ($0.kind.rarity, $0.week) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                let skies = SkyFind.skies(snapshot.finds ?? [])
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(Array(skies.enumerated()), id: \.offset) { index, shown in
                            sky(shown, light: index == 0)
                                .containerRelativeFrame(.horizontal)
                        }
                    }
                }
                .scrollTargetBehavior(.paging)
                .scrollIndicators(skies.count > 1 ? .visible : .hidden)
                .frame(height: 380)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card))
                if skies.count > 1 { Text("Wische nach links für ältere Himmel.").font(.caption).foregroundStyle(DS.Colors.textTertiary) }

                if let state, !state.goals.isEmpty { week(state) }

                if finds.isEmpty {
                    Text("Jede angefangene Routine wird ein Stern und macht das Licht hinter den Hügeln heller. Ist es ganz hell, wartet am Sonntag etwas, das dauerhaft bleibt.")
                        .font(.callout).foregroundStyle(DS.Colors.textSecondary)
                } else {
                    DonnaSectionHeader("Gefunden: \(Set(finds.map(\.kind)).count) von \(SkyFind.Kind.allCases.count)")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                        ForEach(finds) { find in
                            Button { selected = find } label: {
                                VStack(spacing: 6) {
                                    SkyFindView(find: find, accent: DS.Colors.warmAccent).frame(height: 76)
                                    Text(find.kind.title).font(.caption).foregroundStyle(DS.Colors.textPrimary).lineLimit(1).minimumScaleFactor(0.8)
                                    Text(find.kind.rarity.title).font(.caption2).foregroundStyle(Color(skyHex: find.kind.rarity.hex))
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity)
                                .background(Color(skyHex: "#0B0F1E"), in: RoundedRectangle(cornerRadius: DS.Radius.card))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("Jeder vierte Fund ist mindestens selten, jeder zwölfte mindestens episch. Solange dir noch etwas fehlt, kommt nichts doppelt.")
                        .font(.caption).foregroundStyle(DS.Colors.textSecondary)
                }
                Button("Schließen") { dismiss() }.buttonStyle(.donna(.secondary, fillsWidth: true)).keyboardShortcut(.cancelAction)
            }
            .padding(DS.Spacing.section)
        }
        .background(DS.Colors.backgroundPrimary)
        .onAppear {
            state = SkyReward.state(modelContext: modelContext)
            snapshot = WidgetBridge.makeSnapshot(modelContext: modelContext, previous: TestEnvironment.isIsolated ? nil : SkySnapshot.load(), now: .now)
        }
        .alert(selected?.kind.title ?? "", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), presenting: selected) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0.kind.fact) }
        #if os(macOS)
        .frame(width: 520, height: 680)
        #endif
    }

    private func sky(_ finds: [SkyFind], light: Bool) -> some View {
        var part = snapshot
        part.finds = finds
        if !light { part.light = nil }
        return TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion)) { context in
            SkyView(sky: Sky(snapshot: part, at: context.date), accent: DS.Colors.warmAccent,
                    time: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000))
        }
        .background { SkyBackground(accent: DS.Colors.warmAccent, background: DS.Colors.backgroundPrimary) }
    }

    /// Stars up to the goal of the week, one row per routine. The reserve is already taken off.
    private func week(_ state: SkyReward.State) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            DonnaSectionHeader("Das Licht für den nächsten Fund")
            GeometryReader { geo in
                Capsule().fill(DS.Colors.backgroundTertiary)
                Capsule().fill(LinearGradient(colors: [DS.Colors.warmAccent.opacity(0.5), DS.Colors.warmAccent], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(10, geo.size.width * state.shown))
            }
            .frame(height: 10)
            .accessibilityElement()
            .accessibilityLabel("Das Licht ist zu \(Int(state.shown * 100)) Prozent da")
            ForEach(state.goals) { goal in
                HStack(spacing: 5) {
                    Text(goal.title).font(.callout).foregroundStyle(DS.Colors.textPrimary).lineLimit(1)
                    Spacer(minLength: 8)
                    ForEach(0..<max(goal.target, min(goal.done, 7)), id: \.self) { index in
                        Image(systemName: index < goal.done ? "star.fill" : "star").font(.caption)
                            .foregroundStyle(index < goal.done ? DS.Colors.warmAccent : DS.Colors.textTertiary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(goal.title): \(goal.done) Sterne, das Licht braucht \(goal.target)")
            }
            Text("Puffer ist schon eingerechnet: Nicht jedes Mal muss klappen. Was in einer Woche fehlt, wächst in der nächsten weiter.")
                .font(.caption).foregroundStyle(DS.Colors.textSecondary)
        }
    }
}
