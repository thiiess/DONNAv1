import SwiftData
import SwiftUI

/// „Deine Woche am Himmel": the stars of a week are ready to be gathered.
struct WeekFindCard: View {
    @Query private var occurrences: [RoutineOccurrence]
    @Query private var preferences: [Preference]
    @State private var opened: SkyReward.Waiting?
    /// Inside a screen that has its own margins.
    var inset = true
    var onClose: () -> Void = {}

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
                .padding(.horizontal, inset ? DS.Spacing.horizontal : 0)
                .padding(.vertical, inset ? 6 : 0)
            }
        }
        #if os(iOS)
        .fullScreenCover(item: $opened, onDismiss: onClose) { WeekFindScreen(waiting: $0) }
        #else
        .sheet(item: $opened, onDismiss: onClose) { WeekFindScreen(waiting: $0).frame(width: 480, height: 640) }
        #endif
    }
}

/// The stars appear, gather in the middle and become the find of the week.
struct WeekFindScreen: View {
    let waiting: SkyReward.Waiting
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Stage { case stars, gathering, light, find, place }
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
                if let find, stage == .place {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(find.kind.title).font(.system(.title2, design: .serif).weight(.semibold)).foregroundStyle(.white)
                        SkyPlaceView(find: find) { dismiss() }
                    }
                    .frame(maxWidth: 520)
                    .padding(DS.Spacing.section)
                    .padding(.top, 30)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(DS.Colors.backgroundPrimary)
                    .transition(.opacity)
                } else {
                    VStack(spacing: 12) {
                        Spacer()
                        caption
                    }
                    .padding(DS.Spacing.section)
                    .padding(.bottom, 20)
                }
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
            Button("Am Himmel ansehen") { withAnimation(.easeInOut(duration: 0.5)) { stage = .place } }.buttonStyle(.donna(.primary, fillsWidth: true)).padding(.top, 10)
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
    // Read live, so the stars and the light follow a find the moment its screen closes.
    @Query private var occurrences: [RoutineOccurrence]
    @Query private var preferences: [Preference]

    private var finds: [SkyFind] { SkyReward.finds(in: preferences) }
    private var state: SkyReward.State? { SkyReward.state(occurrences: occurrences, preferences: preferences, now: .now) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                sky.frame(height: 340).clipShape(RoundedRectangle(cornerRadius: DS.Radius.card))

                // Full light: collect it right here.
                WeekFindCard(inset: false, onClose: load)
                if let state, !state.goals.isEmpty { week(state) }

                if finds.isEmpty {
                    Text("Jede angefangene Routine wird ein Stern und macht das Licht hinter den Hügeln heller. Ist es ganz hell, kannst du sofort etwas abholen, das dauerhaft bleibt.")
                        .font(.callout).foregroundStyle(DS.Colors.textSecondary)
                }
                DonnaSectionHeader("Deine Sammlung")
                SkyCollection(finds: finds) { selected = $0 }
                if !finds.isEmpty {
                    Text("Tippe auf einen Fund, um ihn an den Himmel zu setzen oder herunterzunehmen.").font(.caption).foregroundStyle(DS.Colors.textSecondary)
                    Text("Jeder vierte Fund ist mindestens selten, jeder zwölfte mindestens episch. Solange dir noch etwas fehlt, kommt nichts doppelt.")
                        .font(.caption).foregroundStyle(DS.Colors.textSecondary)
                }
                Button("Schließen") { dismiss() }.buttonStyle(.donna(.secondary, fillsWidth: true)).keyboardShortcut(.cancelAction)
            }
            .padding(DS.Spacing.section)
        }
        .background(DS.Colors.backgroundPrimary)
        .onAppear(perform: load)
        .sheet(item: $selected, onDismiss: load) { SkyFindSheet(find: $0) }
        #if os(macOS)
        .frame(width: 520, height: 680)
        #endif
    }

    private func load() {
        snapshot = WidgetBridge.makeSnapshot(modelContext: modelContext, previous: TestEnvironment.isIsolated ? nil : SkySnapshot.load(), now: .now)
    }

    private var sky: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion)) { context in
            SkyView(sky: Sky(snapshot: snapshot, at: context.date), accent: DS.Colors.warmAccent,
                    time: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000))
        }
        .background { SkyBackground(accent: DS.Colors.warmAccent, background: DS.Colors.backgroundPrimary) }
    }

    /// The light of the week and, per routine, the stars it brought. The reserve is already taken off.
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
                    // Only what was done: no empty places that read like a mark (run 3, R3-23). The light bar shows the way.
                    ForEach(0..<min(goal.done, 7), id: \.self) { _ in
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(DS.Colors.warmAccent)
                    }
                    if goal.done > 7 { Text("+").font(.caption.weight(.semibold)).foregroundStyle(DS.Colors.warmAccent) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(goal.done == 0 ? goal.title : "\(goal.title): \(goal.done == 1 ? "ein Stern" : "\(goal.done) Sterne")")
            }
            Text("Puffer ist schon eingerechnet: Nicht jedes Mal muss klappen. Was in einer Woche fehlt, wächst in der nächsten weiter.")
                .font(.caption).foregroundStyle(DS.Colors.textSecondary)
        }
    }
}
