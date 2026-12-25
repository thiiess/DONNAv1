import SwiftData
import SwiftUI

/// The look back at today: a star for each routine that was done, the open ones one after
/// another, and what got in the way if the user wants to say it. Nothing is rated and nothing
/// missed is counted; the reasons come back in the weekly check-in.
@MainActor
struct EveningRecap {
    let done: [RoutineOccurrence]
    /// Over, or without a time, and not answered yet.
    let open: [RoutineOccurrence]
    /// Still to come tonight.
    let later: [RoutineOccurrence]

    static let closedKey = "donna_recap_closed"

    /// nil outside the evening, when it is switched off or closed, and on days without routines.
    static func current(in occurrences: [RoutineOccurrence], closedOn: String, settings: NotificationSettings, now: Date) -> EveningRecap? {
        let cal = Calendar.current
        guard let time = settings.evening, closedOn != DateFormatter.isoDate.string(from: now),
              let begins = cal.date(bySettingHour: time.hour ?? 20, minute: time.minute ?? 30, second: 0, of: now), now >= begins else { return nil }
        let today = occurrences.filter { $0.routine?.isActive == true && cal.isDate($0.scheduledDate, inSameDayAs: now) }
            .sorted { ($0.scheduledDate, $0.title) < ($1.scheduledDate, $1.title) }
        guard !today.isEmpty else { return nil }
        let waiting = today.filter { $0.status == .scheduled }
        func isLater(_ o: RoutineOccurrence) -> Bool {
            NotificationPlanner.hasTime(o) && o.scheduledDate.addingTimeInterval(TimeInterval(o.minutes * 60)) > now
        }
        return EveningRecap(done: today.filter { $0.status == .completed }, open: waiting.filter { !isLater($0) }, later: waiting.filter(isLater))
    }

    var text: String {
        // R1-14: no counting what is missing; an invitation instead of a verdict.
        done.isEmpty ? "Magst du kurz auf heute schauen?" : "Heute erledigt: \(done.map(\.title).formatted(.list(type: .and).locale(Locale(identifier: "de_DE"))))."
    }
}

/// Why something did not happen. Optional, one tap, kept on the device.
enum SkipReason {
    static let all = ["Keine Zeit", "Keine Kraft", "Vergessen", "Passte nicht"]

    /// „Keine Zeit (2-mal)": the most frequent ones, most frequent first.
    @MainActor
    static func counted(_ occurrences: [RoutineOccurrence]) -> [(reason: String, count: Int)] {
        let given = occurrences.filter { $0.status == .skipped }.compactMap(\.skippedReason).filter(all.contains)
        return Dictionary(grouping: given) { $0 }.map { (reason: $0.key, count: $0.value.count) }
            .sorted { ($1.count, $0.reason) < ($0.count, $1.reason) }
    }
}

/// „Erledigt" and „Diesmal nicht", then what got in the way.
struct ReviewButtons: View {
    let occurrence: RoutineOccurrence
    let run: (DONNACommand) -> Void
    @State private var asksWhy = false
    @State private var asksLength = false

    /// A quarter, half and three quarters, in round minutes.
    private var lengths: [Int] { occurrence.kind != .build || occurrence.minutes < 20 ? [] : Array(Set([1, 2, 3].map { max(5, occurrence.minutes * $0 / 20 * 5) })).sorted() }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if asksWhy {
                Text("Was kam dazwischen?").font(.callout).foregroundStyle(DS.Colors.textSecondary)
                FlowLayout(spacing: 8) {
                    ForEach(SkipReason.all, id: \.self) { reason in
                        Button(reason) { answer(reason) }.buttonStyle(.donna(.secondary))
                    }
                    Button("Möchte ich nicht sagen") { answer(nil) }.buttonStyle(.donna(.secondary))
                }
            } else if asksLength {
                Text("Wie lange ungefähr? Es zählt genauso.").font(.callout).foregroundStyle(DS.Colors.textSecondary)
                FlowLayout(spacing: 8) {
                    ForEach(lengths, id: \.self) { minutes in
                        Button(WeekGoal.length(minutes)) { asksLength = false; run(.completeOccurrence(id: occurrence.id, minutes: minutes)) }.buttonStyle(.donna(.secondary))
                    }
                }
            } else {
                FlowLayout(spacing: 8) {
                    Button("Erledigt") { run(.completeOccurrence(id: occurrence.id)) }.buttonStyle(.donna)
                    if !lengths.isEmpty { Button("Kürzer gemacht") { withAnimation(DS.animation) { asksLength = true } }.buttonStyle(.donna(.secondary)) }
                    switch occurrence.kind {
                    case .build: Button("Diesmal nicht") { withAnimation(DS.animation) { asksWhy = true } }.buttonStyle(.donna(.secondary))
                    case .must:  Button("Heute nicht") { run(.skipOccurrence(id: occurrence.id, reason: nil)) }.buttonStyle(.donna(.secondary))
                    case .due:   Button("Morgen") { run(.rescheduleOccurrence(id: occurrence.id, newDate: NotificationActionHandler.dayAfter(occurrence))) }.buttonStyle(.donna(.secondary))
                    }
                }
            }
        }
        .onChange(of: occurrence.id) { _, _ in asksWhy = false; asksLength = false }
    }

    private func answer(_ reason: String?) {
        asksWhy = false
        run(.skipOccurrence(id: occurrence.id, reason: reason))
    }
}

struct EveningRecapCard: View {
    let recap: EveningRecap
    let now: Date
    let run: (DONNACommand) -> Void
    let close: () -> Void
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                DonnaSectionHeader("Dein Abend")
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(DS.Colors.textTertiary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Abendrückblick schließen")
            }
            if !recap.done.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(recap.done) { _ in
                        Image(systemName: "star.fill").font(.title3).foregroundStyle(DS.Colors.warmAccent).transition(.scale.combined(with: .opacity))
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(recap.done.count == 1 ? "Ein Stern für heute" : "\(recap.done.count) Sterne für heute")
            }
            Text(recap.text).font(DS.Typography.subheading).foregroundStyle(DS.Colors.textPrimary)
            if let next = recap.open.first {
                Text("Noch offen: „\(next.title)“")
                    .font(.callout).foregroundStyle(DS.Colors.textSecondary)
                ReviewButtons(occurrence: next, run: run)
            } else {
                if let later = recap.later.first {
                    Text("Heute noch geplant: „\(later.title)“ um \(FlexibleTime.clock(later.scheduledDate)).").font(.callout).foregroundStyle(DS.Colors.textSecondary)
                }
                Text(tomorrow).font(.callout).foregroundStyle(DS.Colors.textSecondary)
                Button("Fertig", action: close).buttonStyle(.donna(.secondary))
            }
        }
    }

    private var tomorrow: String {
        let day = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
        let events = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events).sorted { $0.startTime < $1.startTime }
        let tasks = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []).filter { $0.status == .open }
        let occurrences = (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []
        return DayOverview.sentence(of: day, label: "Morgen", events: events, occurrences: occurrences, tasks: tasks)
    }
}
