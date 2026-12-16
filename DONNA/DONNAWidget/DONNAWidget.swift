import SwiftUI
import WidgetKit

struct SkyEntry: TimelineEntry {
    let date: Date
    let snapshot: SkySnapshot
}

struct SkyProvider: TimelineProvider {

    /// Shown in the widget gallery and as placeholder.
    static func sample(now: Date = Date()) -> SkySnapshot {
        let offsets: [Double] = [-6.2, -5.1, -4.3, -4.0, -2.9, -2.1, -1.2, -0.02]
        return SkySnapshot(recent: offsets.map { now.addingTimeInterval($0 * 86_400) }, older: 40)
    }

    func placeholder(in context: Context) -> SkyEntry { SkyEntry(date: .now, snapshot: Self.sample()) }

    func getSnapshot(in context: Context, completion: @escaping (SkyEntry) -> Void) {
        let stored = SkySnapshot.load()
        completion(SkyEntry(date: .now, snapshot: context.isPreview ? (stored ?? Self.sample()) : (stored ?? SkySnapshot())))
    }

    /// The app reloads the widget whenever data changes. The extra entries only move the
    /// seven-day window on at midnight while the app stays closed.
    func getTimeline(in context: Context, completion: @escaping (Timeline<SkyEntry>) -> Void) {
        let snapshot = SkySnapshot.load() ?? SkySnapshot()
        let cal = Calendar.current
        let midnights = (1...7).compactMap { cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: .now)) }
        completion(Timeline(entries: ([.now] + midnights).map { SkyEntry(date: $0, snapshot: snapshot) }, policy: .atEnd))
    }
}

struct SkyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: SkyEntry

    private var isAccessory: Bool {
        #if os(iOS)
        family == .accessoryRectangular || family == .accessoryCircular
        #else
        false
        #endif
    }

    private var isRound: Bool {
        #if os(iOS)
        family == .accessoryCircular
        #else
        false
        #endif
    }

    /// Little room: one find in the sky and one on the hills.
    private var snapshot: SkySnapshot {
        var snapshot = entry.snapshot
        guard family == .systemSmall, let finds = snapshot.finds else { return snapshot }
        let up = finds.filter { $0.kind.ground == nil && !$0.kind.isBackdrop }, down = finds.filter { $0.kind.ground != nil }
        snapshot.finds = finds.filter(\.kind.isBackdrop) + up.prefix(1) + down.prefix(1)
        return snapshot
    }

    var body: some View {
        SkyView(
            sky: Sky(snapshot: snapshot, at: entry.date),
            accent: Color(skyHex: entry.snapshot.accentHex),
            monochrome: renderingMode != .fullColor,
            showsLandscape: !isAccessory
        )
        .padding(isRound ? 8 : 0)
        .containerBackground(for: .widget) {
            SkyBackground(accent: Color(skyHex: entry.snapshot.accentHex), background: Color(skyHex: entry.snapshot.backgroundHex))
        }
    }
}

struct SkyWidget: Widget {
    private var families: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular]
        #else
        [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DONNASky", provider: SkyProvider()) { SkyWidgetView(entry: $0) }
            .configurationDisplayName("Sternenhimmel")
            .description("Jede erledigte Routine wird ein Stern. Sterne verschwinden nicht, wenn mal etwas ausfällt.")
            .supportedFamilies(families)
            .contentMarginsDisabled()
    }
}

@main
struct DONNAWidgetBundle: WidgetBundle {
    var body: some Widget {
        DayWidget()
        SkyWidget()
        #if os(iOS)
        NextUpLiveActivity()
        LearnLiveActivity()
        #endif
    }
}
