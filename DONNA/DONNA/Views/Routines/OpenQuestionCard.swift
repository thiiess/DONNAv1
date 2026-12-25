import SwiftData
import SwiftUI

/// What DONNA needs to know about a routine right now: when it should happen, or how it went.
/// Always in the same place (top of the chat and of „Routinen"), until it is answered.
struct OpenQuestionCard: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var occurrences: [RoutineOccurrence]
    @State private var router = AppRouter.shared
    @State private var picked: RoutineOccurrence?
    @AppStorage(EveningRecap.closedKey) private var recapClosedOn = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = Self.clock(context.date)
            Group {
                // One at a time; a tapped notification goes first, then the look back at the day.
                if router.focusedOccurrence == nil,
                   let recap = EveningRecap.current(in: occurrences, closedOn: recapClosedOn, settings: NotificationSettings(defaults: .standard), now: now) {
                    frame(EveningRecapCard(recap: recap, now: now, run: run) {
                        withAnimation(DS.animation) { recapClosedOn = DateFormatter.isoDate.string(from: now) }
                    })
                } else if case let must = MustCard.items(in: occurrences, now: now), !must.isEmpty {
                    frame(MustCard(items: must, run: run))
                } else if let question = OpenQuestion.next(in: occurrences, focus: router.focusedOccurrence, now: now) {
                    card(question, now: now)
                }
            }
            .padding(.horizontal, DS.Spacing.horizontal)
            .padding(.vertical, 8)
        }
        .sheet(item: $picked) { OccurrenceTimeSheet(occurrence: $0) }
    }

    /// Whether the card has something to ask right now (TopCard shows nothing else then).
    static func hasContent(occurrences: [RoutineOccurrence], closedOn: String, focus: UUID?, now date: Date) -> Bool {
        let now = clock(date)
        if focus == nil, EveningRecap.current(in: occurrences, closedOn: closedOn, settings: NotificationSettings(defaults: .standard), now: now) != nil { return true }
        if !MustCard.items(in: occurrences, now: now).isEmpty { return true }
        return OpenQuestion.next(in: occurrences, focus: focus, now: now) != nil
    }

    /// `-donna_recap YES` in demo mode: it is a quarter to nine in the evening.
    static func clock(_ now: Date) -> Date {
        #if DEBUG
        if TestEnvironment.isDemo, UserDefaults.standard.bool(forKey: "donna_recap") {
            return Calendar.current.date(bySettingHour: 20, minute: 45, second: 0, of: now) ?? now
        }
        #endif
        return now
    }

    private func frame(_ content: some View) -> some View {
        // Largest text (R1-12): the card scrolls inside a bounded height, so the question is
        // never cut off and the chat's text field stays on screen.
        ViewThatFits(in: .vertical) {
            content.fixedSize(horizontal: false, vertical: true)
            ScrollView { content.fixedSize(horizontal: false, vertical: true) }
        }
            .frame(maxHeight: typeSize.isAccessibilitySize ? 420 : nil)
            // As tall as its content (up to the cap), never stretched with empty space.
            .fixedSize(horizontal: false, vertical: true)
            // Still large, and the question with all its buttons fits without scrolling.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(16)
            .frame(maxWidth: 560, alignment: .leading)
            .background(DS.Colors.backgroundTertiary, in: RoundedRectangle(cornerRadius: DS.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card).stroke(DS.Colors.warmAccent.opacity(0.35), lineWidth: 1))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func card(_ question: OpenQuestion, now: Date) -> some View {
        let occ = question.occurrence
        let cal = Calendar.current
        let day = Calendar.current.isDate(occ.scheduledDate, inSameDayAs: now) ? "heute" : "morgen"
        return frame(VStack(alignment: .leading, spacing: 10) {
            DonnaSectionHeader(question.kind == .time ? "Uhrzeit offen" : "Wie lief es?")
            switch question.kind {
            case .time:
                Text("Wann passt dir „\(occ.title)“ \(day)?").font(DS.Typography.subheading).foregroundStyle(DS.Colors.textPrimary)
                Text("\(occ.minutes) Minuten. Die Vorschläge passen zu deinen Terminen.").font(.caption).foregroundStyle(DS.Colors.textSecondary)
                FlowLayout(spacing: 8) {
                    ForEach(FlexibleTime.slots(for: occ, modelContext: modelContext, now: now), id: \.self) { start in
                        Button("Um \(FlexibleTime.clock(start))") { run(.rescheduleOccurrence(id: occ.id, newDate: start)) }.buttonStyle(.donna)
                    }
                    Button("Andere Uhrzeit") { picked = occ }.buttonStyle(.donna(.secondary))
                    Button("\(day.capitalized) nicht") { run(.skipOccurrence(id: occ.id, reason: nil)) }.buttonStyle(.donna(.secondary))
                }
            case .review:
                Text("\(name(occ)) war \(cal.isDate(occ.scheduledDate, inSameDayAs: now) ? "" : "gestern ")für \(FlexibleTime.clock(occ.scheduledDate)) Uhr geplant.").font(DS.Typography.subheading).foregroundStyle(DS.Colors.textPrimary)
                ReviewButtons(occurrence: occ, run: run)
            }
        })
    }

    /// „Fußball“ (Sport): the routine it counts for.
    private func name(_ occ: RoutineOccurrence) -> String {
        occ.titleOverride != nil ? "„\(occ.title)“ (\(occ.routine?.title ?? "Routine"))" : "„\(occ.title)“"
    }

    private func run(_ command: DONNACommand) {
        router.focusedOccurrence = nil
        withAnimation(DS.animation) { _ = CommandHandler(modelContext: modelContext).execute(command) }
    }
}

/// Which question comes first. Pure, so it can be tested.
@MainActor
struct OpenQuestion {
    enum Kind { case time, review }
    let kind: Kind
    let occurrence: RoutineOccurrence

    static func next(in occurrences: [RoutineOccurrence], focus: UUID?, now: Date = Date(), defaults: UserDefaults = .standard) -> OpenQuestion? {
        let cal = Calendar.current
        // The day of coming back asks nothing old (run 3, R3-06); a tapped notification still counts.
        if focus == nil, ReturnFlow.isReturnDay(now: now, defaults: defaults) { return nil }
        let open = occurrences.filter { $0.status == .scheduled && $0.routine?.isActive == true && $0.kind == .build }
            .sorted { ($0.scheduledDate, $0.title) < ($1.scheduledDate, $1.title) }
        func needsTime(_ o: RoutineOccurrence) -> Bool { o.routine?.isFlexible == true && !NotificationPlanner.hasTime(o) }
        // Until the end of the next day; a late training is often answered the morning after.
        let since = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now)) ?? now
        func isOver(_ o: RoutineOccurrence) -> Bool {
            NotificationPlanner.hasTime(o) && o.scheduledDate.addingTimeInterval(TimeInterval(o.minutes * 60)) < now && o.scheduledDate >= since
        }
        // The one whose notification was tapped.
        if let focus, let occ = open.first(where: { $0.id == focus }) {
            if needsTime(occ) { return OpenQuestion(kind: .time, occurrence: occ) }
            if isOver(occ) { return OpenQuestion(kind: .review, occurrence: occ) }
        }
        let hour = cal.component(.hour, from: now)
        if hour < 21, let today = open.first(where: { needsTime($0) && cal.isDate($0.scheduledDate, inSameDayAs: now) }) {
            return OpenQuestion(kind: .time, occurrence: today)
        }
        if let over = open.last(where: isOver) { return OpenQuestion(kind: .review, occurrence: over) }
        guard hour >= 17, let tomorrow = cal.date(byAdding: .day, value: 1, to: now) else { return nil }
        return open.first { needsTime($0) && cal.isDate($0.scheduledDate, inSameDayAs: tomorrow) }.map { OpenQuestion(kind: .time, occurrence: $0) }
    }
}

/// Day and time for this one entry; the routine itself stays as it is.
struct OccurrenceTimeSheet: View {
    let occurrence: RoutineOccurrence
    @Environment(\.modelContext) private var modelContext
    @State private var date: Date
    @State private var place: String

    init(occurrence: RoutineOccurrence) {
        self.occurrence = occurrence
        _place = State(initialValue: occurrence.place ?? "")
        let cal = Calendar.current
        _date = State(initialValue: NotificationPlanner.hasTime(occurrence) ? occurrence.scheduledDate
            : cal.date(bySettingHour: 18, minute: 0, second: 0, of: occurrence.scheduledDate) ?? occurrence.scheduledDate)
    }

    var body: some View {
        EditorSheet(title: occurrence.title, canSave: true, onSave: {
            AppRouter.shared.focusedOccurrence = nil
            let typed = place.trimmingCharacters(in: .whitespacesAndNewlines)
            _ = CommandHandler(modelContext: modelContext).execute(.rescheduleOccurrence(id: occurrence.id, newDate: date, place: typed.isEmpty ? .clear : .set(typed)))
        }) {
            DatePicker("Tag", selection: $date, displayedComponents: .date)
            DatePicker("Um", selection: $date, displayedComponents: .hourAndMinute)
            let slots = FlexibleTime.slots(for: occurrence, modelContext: modelContext)
            if !slots.isEmpty {
                EditorSection("Passt zu deinen Terminen") {
                    FlowLayout(spacing: 8) {
                        ForEach(slots, id: \.self) { start in
                            ChoiceChip(label: FlexibleTime.clock(start), isOn: start == date) { date = start }
                        }
                    }
                }
            }
            PlaceField(place: $place)
            Text("Gilt nur für dieses Mal. Die Routine bleibt, wie sie ist.").font(.caption).foregroundStyle(DS.Colors.textTertiary)
        }
    }
}

/// At most one card above a list (run 1, R1-19): first what waits for an answer (the routine
/// question, then a hint for this tab), the find of the week only when nothing else is there.
struct TopCard: View {
    let tab: AppTab
    @Query private var occurrences: [RoutineOccurrence]
    @Query(filter: #Predicate<ChatMessage> { $0.tabRaw != nil && $0.actionsJSON != nil }) private var hints: [ChatMessage]
    @AppStorage(EveningRecap.closedKey) private var recapClosedOn = ""
    @State private var router = AppRouter.shared

    var body: some View {
        TimelineView(.everyMinute) { context in
            if OpenQuestionCard.hasContent(occurrences: occurrences, closedOn: recapClosedOn, focus: router.focusedOccurrence, now: context.date) {
                OpenQuestionCard()
            } else if hints.contains(where: { $0.tabRaw == tab.rawValue && HintPayload(message: $0) != nil }) {
                HintCard(tab: tab)
            } else {
                WeekFindCard()
            }
        }
    }
}
