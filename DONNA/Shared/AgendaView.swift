import SwiftUI

/// The day widget in three sizes. Also drawn in the app's demo mode.
struct AgendaView: View {
    enum Size { case small, medium, large }
    let plan: DayPlan
    let date: Date
    let size: Size

    private var accent: Color { Color(skyHex: plan.accentHex) }
    private let primary = Color.white.opacity(0.92)
    private let secondary = Color.white.opacity(0.62)
    private var tomorrow: Date { Calendar.current.date(byAdding: .day, value: 1, to: date) ?? date }

    private func style(_ format: Date.FormatStyle) -> Date.FormatStyle { format.locale(Locale(identifier: "de_DE")) }

    var body: some View {
        let today = plan.upcoming(on: date, at: date)
        VStack(alignment: .leading, spacing: size == .small ? 6 : 8) {
            HStack(alignment: .firstTextBaseline) {
                // As text: `Text(_:format:)` would take the language of the widget's surroundings („Wed").
                Text(date.formatted(style(.dateTime.weekday(size == .small ? .abbreviated : .wide).day().month(size == .small ? .defaultDigits : .wide))))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                Spacer(minLength: 0)
            }
            if size == .small { small(today) } else { rows(today) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Small: one thing

    @ViewBuilder
    private func small(_ today: [DayPlan.Item]) -> some View {
        if let next = today.first {
            Text(next.start <= date ? "bis \(DayPlan.clock(next.end))" : DayPlan.clock(next.start))
                .font(.system(.title, design: .serif).weight(.semibold).monospacedDigit())
                .foregroundStyle(primary)
                .minimumScaleFactor(0.7)
            Text(next.title).font(.subheadline.weight(.medium)).foregroundStyle(primary).lineLimit(2).privacySensitive()
            if today.count > 1 {
                Spacer(minLength: 0)
                Text("danach \(DayPlan.clock(today[1].start))").font(.caption2).foregroundStyle(secondary)
                Text(today[1].title).font(.caption.weight(.medium)).foregroundStyle(secondary).lineLimit(1).privacySensitive()
            }
        } else {
            Text("Heute steht nichts mehr an.").font(.subheadline).foregroundStyle(primary)
            if let first = plan.upcoming(on: tomorrow, at: date).first {
                Spacer(minLength: 0)
                Text("Morgen \(DayPlan.clock(first.start))").font(.caption).foregroundStyle(secondary)
                Text(first.title).font(.caption).foregroundStyle(secondary).lineLimit(1).privacySensitive()
            }
        }
    }

    // MARK: Medium and large: the day

    @ViewBuilder
    private func rows(_ today: [DayPlan.Item]) -> some View {
        let room = size == .medium ? 4 : 10
        let untimed = plan.untimed(on: date)
        // With little room, what has a time comes first.
        let all = untimed.count + today.count > room ? today + untimed : untimed + today
        if all.isEmpty {
            Text("Heute steht nichts mehr an.").font(.subheadline).foregroundStyle(primary)
        }
        ForEach(all.prefix(all.count > room ? room - 1 : room)) { row($0) }
        if all.count > room {
            Text("und \(all.count - room + 1) weitere").font(.caption).foregroundStyle(secondary)
        }
        let left = room - all.count - 1
        let next = plan.upcoming(on: tomorrow, at: date)
        if left > 0, !next.isEmpty {
            Text("Morgen").font(.caption.weight(.semibold)).foregroundStyle(accent).padding(.top, 2)
            ForEach(next.prefix(left)) { row($0) }
        }
    }

    private func row(_ item: DayPlan.Item) -> some View {
        HStack(spacing: 8) {
            Text(item.hasTime ? DayPlan.clock(item.start) : "")
                .font(.caption.monospacedDigit())
                .foregroundStyle(secondary)
                .frame(width: 38, alignment: .leading)
            Image(systemName: item.kind == .event ? "circle.fill" : item.kind == .task ? "circle" : "arrow.clockwise")
                .font(.system(size: item.kind == .event ? 6 : 9))
                .foregroundStyle(accent)
                .frame(width: 10)
            Text(item.title).font(.subheadline).foregroundStyle(primary).lineLimit(1).privacySensitive()
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
