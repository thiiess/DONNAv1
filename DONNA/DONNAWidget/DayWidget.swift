import SwiftUI
import WidgetKit

struct DayEntry: TimelineEntry {
    let date: Date
    let plan: DayPlan
}

struct DayProvider: TimelineProvider {
    static func sample(now: Date = Date()) -> DayPlan {
        func item(_ title: String, _ hours: Double, _ kind: DayPlan.Item.Kind) -> DayPlan.Item {
            let start = now.addingTimeInterval(hours * 3600)
            return .init(id: UUID(), title: title, start: start, end: start.addingTimeInterval(3600), hasTime: true, kind: kind)
        }
        return DayPlan(items: [item("Seminar", 1, .event), item("Sport", 4, .routine), item("Kochen mit Lea", 6, .event)])
    }

    func placeholder(in context: Context) -> DayEntry { DayEntry(date: .now, plan: Self.sample()) }
    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        completion(DayEntry(date: .now, plan: DayPlan.load() ?? (context.isPreview ? Self.sample() : DayPlan())))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let plan = DayPlan.load() ?? DayPlan()
        completion(Timeline(entries: ([.now] + plan.changes(after: .now)).map { DayEntry(date: $0, plan: plan) }, policy: .atEnd))
    }
}

struct DayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DayEntry

    var body: some View {
        content
            .environment(\.locale, Locale(identifier: "de_DE"))
            .widgetURL(URL(string: "donna://calendar"))
            .containerBackground(for: .widget) { Color(skyHex: entry.plan.backgroundHex) }
    }

    @ViewBuilder
    private var content: some View {
        let next = entry.plan.upcoming(on: entry.date, at: entry.date).first
        switch family {
        #if os(iOS)
        case .accessoryInline:
            if let next { Text("\(DayPlan.clock(next.start)) \(next.title)").privacySensitive() } else { Text("Nichts mehr geplant") }
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                if let next {
                    Text(next.start <= entry.date ? "bis \(DayPlan.clock(next.end))" : DayPlan.clock(next.start)).font(.headline.monospacedDigit())
                    Text(next.title).lineLimit(2).privacySensitive()
                } else {
                    Text("Heute steht nichts mehr an.")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        #endif
        case .systemMedium: AgendaView(plan: entry.plan, date: entry.date, size: .medium)
        case .systemLarge:  AgendaView(plan: entry.plan, date: entry.date, size: .large)
        default:            AgendaView(plan: entry.plan, date: entry.date, size: .small)
        }
    }
}

struct DayWidget: Widget {
    private var families: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline]
        #else
        [.systemSmall, .systemMedium, .systemLarge]
        #endif
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DONNADay", provider: DayProvider()) { DayWidgetView(entry: $0) }
            .configurationDisplayName("Was ansteht")
            .description("Der nächste Termin oder dein ganzer Tag, mit Titeln.")
            .supportedFamilies(families)
    }
}
