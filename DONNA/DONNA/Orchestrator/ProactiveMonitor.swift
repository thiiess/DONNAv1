import Foundation
import SwiftData
#if os(iOS)
import BackgroundTasks
#endif

// MARK: - ProactiveMonitor

/// Runs periodic scans to detect issues the user may have missed:
/// calendar conflicts, sleep deficit streaks, and forgotten routines.
/// Also triggers PatternExtractor + ProfileUpdater on each run.
///
/// Deduplication: issue keys are persisted in UserDefaults so the same
/// proposal is not inserted more than once per day.
@MainActor
final class ProactiveMonitor {

    static let bgRefreshIdentifier = "com.donna.proactive-refresh"

    private let conflictDetector = ConflictDetector()
    /// Fundament: max. 1 Vorschlag gleichzeitig. Set once a scan has posted a proposal,
    /// or when an earlier proactive proposal is still unread — detectors run in priority
    /// order, so the most important open issue wins and the rest waits for a later scan.
    private var proposalBudgetUsed = false

    /// The time and the storage of seen keys and preferences. The app uses the real clock and
    /// the standard defaults; simulated weeks (run 3) pass their own, one storage per person.
    let clock: () -> Date
    let defaults: UserDefaults

    init(now: @escaping () -> Date = Date.init, defaults: UserDefaults = .standard) {
        self.clock = now
        self.defaults = defaults
    }

    // MARK: - Background task scheduling

    static func scheduleNextBackgroundRefresh() {
        #if os(iOS)
        let request = BGAppRefreshTaskRequest(identifier: bgRefreshIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 24 * 3600)
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }

    // MARK: - Main entry point

    /// Full scan: update learned profile + proactive issue detection.
    /// Safe to call on app foreground and from the background refresh handler.
    func run(modelContext: ModelContext) {
        let now = clock()
        proposalBudgetUsed = ((try? modelContext.fetch(FetchDescriptor<ChatMessage>())) ?? [])
            .contains { $0.role == .assistant && (($0.outputType == .proposal && !$0.isRead)
                // … or when its buttons are still waiting for an answer from today.
                || ($0.actionsJSON != nil && now.timeIntervalSince($0.timestamp) < 86_400)) }
        runLearningCycle(modelContext: modelContext)
        // Coming back after days away: one message, no old hints or questions (run 3, R3-06).
        if ReturnFlow.isReturnDay(now: now, defaults: defaults) {
            welcomeBack(modelContext: modelContext, now: now)
            return
        }
        if let hint = Activities.duplicateHint(modelContext: modelContext) { post(hint, modelContext: modelContext) }
        if let hint = Activities.hint(modelContext: modelContext, now: now) { post(hint, modelContext: modelContext) }
        detectCalendarConflicts(modelContext: modelContext, now: now)
        detectForgottenRoutines(modelContext: modelContext)
        detectRecoveryPattern(modelContext: modelContext, now: now)
        if let hint = PlanFit.hint(modelContext: modelContext, now: now, defaults: defaults), post(hint, modelContext: modelContext) {
            PlanFit.markAsked(hint.key, now: now, defaults: defaults)
        }
        if let hint = Preparation.hint(modelContext: modelContext, extra: ExternalCalendars.shared.events, now: now) { post(hint, modelContext: modelContext) }
        for hint in DayAdvisor.hints(modelContext: modelContext, extra: ExternalCalendars.shared.events, now: now) { post(hint, modelContext: modelContext) }
        detectSomedayStack(modelContext: modelContext, now: now)
        detectYearlyVisit(modelContext: modelContext, now: now)
        detectRepeatedEvents(modelContext: modelContext, now: now)
        if let hint = Preparation.learningHabit(modelContext: modelContext, now: now) { post(hint, modelContext: modelContext) }
        postNightNoteIfLate(modelContext: modelContext, now: now)
        reaskUnansweredQuestion(modelContext: modelContext, now: now)
    }

    /// „Schön, dass du da bist. Was soll diese Woche bleiben?" once on the day of the return.
    /// It does not wait for other hints: there are none that day.
    private func welcomeBack(modelContext: ModelContext, now: Date) {
        guard let hint = ReturnFlow.welcome(modelContext: modelContext, now: now) else { return }
        var keys = loadSeenKeys()
        guard keys[hint.key] == nil else { return }
        let result = CommandHandler(modelContext: modelContext, now: clock).execute(.postAssistantMessage(
            content: hint.text, outputType: .interpretation, isLocalOnly: true,
            actionsJSON: HintPayload(kind: hint.kind, actions: hint.actions).json))
        guard case .success = result else { return }
        keys[hint.key] = now.timeIntervalSince1970
        defaults.set(keys, forKey: Self.seenKeysStoreKey)
    }

    // MARK: - Context memory: re-ask once (V2-S3)

    private static let reaskedKey = "reasked_question_ids"
    static let reaskPrefix = "Kurz nachgefragt: "

    /// If the conversation ended on a DONNA question the user never answered, ask it
    /// once more after 24 hours, lightly reworded — then never again (spec V2-S3).
    /// Posted as a clarification, so the user's reply flows into the normal
    /// clarification-answer path of the assistant client.
    private func reaskUnansweredQuestion(modelContext: ModelContext, now: Date? = nil) {
        let now = now ?? clock()
        let messages = (try? modelContext.fetch(
            FetchDescriptor<ChatMessage>(sortBy: [SortDescriptor(\.timestamp)])
        )) ?? []
        guard let last = messages.last(where: { !$0.isBriefing }),
              last.role == .assistant,
              last.outputType == .clarification,
              !last.isLocalOnly,
              !last.content.hasPrefix(Self.reaskPrefix) else { return }

        let age = now.timeIntervalSince(last.timestamp)
        guard age >= 24 * 3600, age <= 7 * 24 * 3600 else { return }

        var asked = Set(defaults.stringArray(forKey: Self.reaskedKey) ?? [])
        guard !asked.contains(last.id.uuidString) else { return }

        let result = CommandHandler(modelContext: modelContext, now: clock).execute(.postAssistantMessage(
            content: Self.reaskPrefix + last.content,
            outputType: .clarification
        ))
        if case .success = result {
            asked.insert(last.id.uuidString)
            defaults.set(Array(asked), forKey: Self.reaskedKey)
        }
    }

    // MARK: - Repeated one-off events → series (V2-S5)

    private static let askedPatternsKey = "pattern_series_asked"

    /// The same event title on the same weekday at the same hour 3+ times in the last six
    /// weeks, entered as one-offs → ask once whether it should become a series.
    private func detectRepeatedEvents(modelContext: ModelContext, now: Date? = nil) {
        let now = now ?? clock()
        let cal = Calendar.current
        let from = cal.date(byAdding: .day, value: -42, to: now) ?? now
        let events = ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? [])
            .filter { $0.seriesID == nil && !$0.isAnnual && !$0.spansWholeDay
                && $0.startTime >= from && $0.startTime <= now }

        struct Pattern: Hashable { let title: String; let weekday: Int; let hour: Int }
        let groups = Dictionary(grouping: events) {
            Pattern(title: $0.title.trimmingCharacters(in: .whitespaces).lowercased(),
                    weekday: cal.component(.weekday, from: $0.startTime),
                    hour: cal.component(.hour, from: $0.startTime))
        }

        var asked = Set(defaults.stringArray(forKey: Self.askedPatternsKey) ?? [])
        for (pattern, matches) in groups where matches.count >= 3 {
            // Distinct weeks only — three entries on one day are not a weekly habit.
            let weeks = Set(matches.map { cal.component(.weekOfYear, from: $0.startTime) })
            guard weeks.count >= 3 else { continue }
            let key = "\(pattern.title)|\(pattern.weekday)|\(pattern.hour)"
            guard !asked.contains(key), let sample = matches.max(by: { $0.startTime < $1.startTime }) else { continue }

            let weekday = Self.weekdayName(sample.startTime)
            let time = Self.briefingTimeFormatter.string(from: sample.startTime)
            let posted = post(Hint(
                key: "series_" + key, kind: .series,
                text: "„\(sample.title)“ steht oft \(weekday)s um \(time) Uhr in deinem Kalender. Soll daraus ein wöchentlicher Serientermin werden?",
                actions: [.command("Als Serie anlegen", ["type": "repeatEvent", "eventID": sample.id.uuidString, "recurrence": "weekly"]), .reject("Nein")]
            ), modelContext: modelContext)
            if posted { asked.insert(key) }   // asked once — never again (spec V2-S5)
        }
        defaults.set(Array(asked), forKey: Self.askedPatternsKey)
    }

    private static func weekdayName(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEEE"
        return f.string(from: date).lowercased()
    }

    // MARK: - Night note (V2-S7)

    private static let nightNoteKey = "night_note_shown"

    /// After 22:00 DONNA says once that planning can wait until morning — then never again.
    private func postNightNoteIfLate(modelContext: ModelContext, now: Date? = nil) {
        let now = now ?? clock()
        let hour = Calendar.current.component(.hour, from: now)
        guard hour >= 22 || hour < 5,
              !defaults.bool(forKey: Self.nightNoteKey) else { return }
        let result = CommandHandler(modelContext: modelContext, now: clock).execute(.postAssistantMessage(
            content: "Es ist spät. Du kannst mir auch morgen früh sagen, was du planst.",
            outputType: .interpretation
        ))
        if case .success = result {
            defaults.set(true, forKey: Self.nightNoteKey)
        }
    }

    // MARK: - Someday stack (V2-S6)

    /// Once a week: if undated tasks have been waiting for a week or more, ask gently
    /// whether one of them is due now. Never on a recovery day.
    private func detectSomedayStack(modelContext: ModelContext, now: Date? = nil) {
        let now = now ?? clock()
        let prefs = (try? modelContext.fetch(FetchDescriptor<Preference>())) ?? []
        guard !prefs.contains(where: { $0.key == CommandHandler.recoveryKey(for: now) }) else { return }

        let tasks = (try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []
        let waiting = tasks.filter { TaskListView.isSomeday($0) && $0.blocker(in: tasks) == nil }
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: now) ?? now
        guard waiting.contains(where: { $0.createdAt < weekAgo }) else { return }

        guard let oldest = waiting.min(by: { $0.createdAt < $1.createdAt }) else { return }
        let cal = Calendar.current
        let slot = FocusTime.nextSlot(modelContext: modelContext, now: now)
        let hour = cal.component(.hour, from: slot)
        let dayName = cal.isDate(slot, inSameDayAs: cal.date(byAdding: .day, value: 1, to: now) ?? now) ? "Morgen"
            : slot.formatted(Date.FormatStyle(locale: Locale(identifier: "de_DE")).weekday(.wide))
        let content = waiting.count == 1
            ? "„\(oldest.title)“ wartet ohne Datum. Ist das jetzt dran?"
            : "\(waiting.count) Aufgaben warten ohne Datum, am längsten „\(oldest.title)“. Ist die jetzt dran?"
        post(Hint(key: "someday_stack_" + Self.weeklySummaryStoreKey(for: now), kind: .someday, text: content, actions: [
            .command("\(dayName) um \(hour) Uhr", ["type": "updateTask", "taskID": oldest.id.uuidString, "dueDate": DateFormatter.isoDate.string(from: slot), "dueHour": hour, "dueMinute": 0]),
            .reject("Noch nicht"),
        ]), modelContext: modelContext)
    }

    // MARK: - Recovery pattern (V2-S3)

    /// 3+ recovery days within 14 days → ask once whether DONNA should plan less overall.
    /// Deduplicated per ISO week via seenKeys, so it surfaces at most weekly.
    private func detectRecoveryPattern(modelContext: ModelContext, now: Date? = nil) {
        let now = now ?? clock()
        let cutoff = Calendar.current.date(byAdding: .day, value: -14, to: now) ?? now
        let prefix = CommandHandler.recoveryKeyPrefix
        let recent = ((try? modelContext.fetch(FetchDescriptor<Preference>())) ?? [])
            .filter { $0.key.hasPrefix(prefix) }
            .compactMap { DateFormatter.isoDate.date(from: String($0.key.dropFirst(prefix.count))) }
            .filter { $0 >= cutoff && $0 <= now }
        guard recent.count >= 3 else { return }

        post(Hint(key: "recovery_pattern_" + Self.weeklySummaryStoreKey(for: now), kind: .recovery,
                  text: "In den letzten zwei Wochen gab es mehrere Erholungstage. Sollen wir zusammen schauen, was weniger werden kann?",
                  actions: [HintAction(label: "Zusammen schauen", effect: .say, value: WeeklyCheckIn.startLabel), .reject("Nein")]),
             modelContext: modelContext)
    }

    // MARK: - Yearly visits (V2-S6)

    private static let yearlyWords = ["zahnarzt", "zahnärztin", "hautarzt", "augenarzt", "frauenarzt", "vorsorge", "tüv", "inspektion", "impfung", "check-up", "checkup"]

    /// About eleven months after a single visit that usually comes once a year.
    private func detectYearlyVisit(modelContext: ModelContext, now: Date? = nil) {
        let now = now ?? clock()
        let events = (try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []
        let tasks = (try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []
        func days(_ date: Date) -> Double { now.timeIntervalSince(date) / 86_400 }
        guard let visit = events.first(where: { event in
            let title = event.title.lowercased()
            return event.seriesID == nil && !event.isAnnual && (325...360).contains(days(event.startTime))
                && Self.yearlyWords.contains { title.contains($0) }
                && !events.contains { $0.title.lowercased() == title && days($0.startTime) < 300 }
                && !tasks.contains { $0.title.lowercased().contains(title) && days($0.createdAt) < 60 }
        }) else { return }
        post(Hint(key: "yearly_\(visit.id.uuidString)", kind: .checkup,
                  text: "„\(visit.title)“ war vor knapp einem Jahr. Soll ich eine Aufgabe für einen neuen Termin anlegen?",
                  actions: [.command("Aufgabe anlegen", ["type": "createTask", "title": "\(visit.title): neuen Termin machen", "priority": "none"]), .reject("Nicht nötig")]),
             modelContext: modelContext)
    }

    // MARK: - Learning cycle

    @discardableResult
    private func runLearningCycle(modelContext: ModelContext) -> PatternResult {
        let extractor = PatternExtractor()
        let updater = ProfileUpdater(context: modelContext)
        let patterns = extractor.extract(from: modelContext)
        updater.update(with: patterns)
        return patterns
    }

    // MARK: - Calendar conflict detection

    /// One calm message per scan at most (Fundament: max. 1 Vorschlag gleichzeitig).
    /// Only timed events in the next 7 days count — all-day entries are day markers, and
    /// a weekly series must not produce one warning per instance.
    private func detectCalendarConflicts(modelContext: ModelContext, now: Date? = nil) {
        let now = now ?? clock()
        let horizon = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now
        let events = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events)
            .filter { $0.startTime > now && $0.startTime < horizon && !$0.isAnnual && !$0.spansWholeDay }
            .sorted { $0.startTime < $1.startTime }

        var pairs: [(CalendarEvent, CalendarEvent)] = []
        for i in 0..<events.count {
            for j in (i + 1)..<events.count {
                let a = events[i], b = events[j]
                // Two entries of other calendars are none of DONNA's business.
                if a.startTime < b.endTime && b.startTime < a.endTime && !(a.isExternal && b.isExternal) { pairs.append((a, b)) }
            }
        }
        guard let (a, b) = pairs.first else { return }

        let keys = pairs.map { pair in
            "conflict_overlap_" + [pair.0.id.uuidString, pair.1.id.uuidString].sorted().joined(separator: "_")
        }.sorted()
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "de_DE")
        fmt.dateFormat = "EEE HH:mm"
        let extra = pairs.count > 1 ? " (und \(pairs.count - 1) weitere Überschneidungen diese Woche)" : ""
        post(Hint(key: keys.joined(separator: "|"), kind: .conflict,
                  text: "„\(a.title)“ und „\(b.title)“ überschneiden sich am \(fmt.string(from: a.startTime))\(extra). Soll einer davon verschoben werden?",
                  actions: Self.waysOut(of: a, b, events: events, now: now) + [.reject("So lassen")], day: a.startTime, entries: [a.id, b.id]),
             modelContext: modelContext)
    }

    /// The later one right after the earlier one, or the earlier one right before the later
    /// one — if that time is free and reasonable.
    static func waysOut(of a: CalendarEvent, _ b: CalendarEvent, events: [CalendarEvent], now: Date) -> [HintAction] {
        let cal = Calendar.current
        func action(_ event: CalendarEvent, start: Date) -> HintAction? {
            let end = start.addingTimeInterval(event.endTime.timeIntervalSince(event.startTime))
            let hours = (cal.component(.hour, from: start), cal.component(.hour, from: end))
            guard !event.isLocked, event.modelContext != nil, start > now, cal.isDate(start, inSameDayAs: event.startTime), cal.isDate(end, inSameDayAs: start),
                  hours.0 >= 8, hours.1 < 22,
                  !events.contains(where: { $0.id != event.id && start < $0.endTime && $0.startTime < end }) else { return nil }
            let s = cal.dateComponents([.hour, .minute], from: start), e = cal.dateComponents([.hour, .minute], from: end)
            return .command("„\(event.title)“ auf \(briefingTimeFormatter.string(from: start))", [
                "type": "updateEvent", "eventID": event.id.uuidString, "date": DateFormatter.isoDate.string(from: start),
                "startHour": s.hour ?? 0, "startMinute": s.minute ?? 0, "endHour": e.hour ?? 0, "endMinute": e.minute ?? 0,
            ])
        }
        return [action(b, start: a.endTime), action(a, start: b.startTime.addingTimeInterval(-a.endTime.timeIntervalSince(a.startTime)))].compactMap { $0 }
    }

    // MARK: - Forgotten routine detection

    private func detectForgottenRoutines(modelContext: ModelContext) {
        let now = clock()
        let occurrences = (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []

        // With a time, OpenQuestionCard asks today and tomorrow; this is for what is older.
        let today = Calendar.current.startOfDay(for: now)
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today) ?? today
        let forgotten = occurrences.filter {
            $0.status == .scheduled && $0.kind == .build && $0.scheduledDate < (NotificationPlanner.hasTime($0) ? yesterday : today)
        }

        // RoutineScheduler pre-generates one occurrence per calendar day, so a routine
        // missed for N days leaves N past-due occurrences behind. Consolidate them into
        // one proposal per routine rather than one per occurrence.
        var groups: [UUID: [RoutineOccurrence]] = [:]
        for occ in forgotten {
            guard let routineID = occ.routine?.id else { continue }
            groups[routineID, default: []].append(occ)
        }

        for group in groups.values {
            let sorted = group.sorted { $0.scheduledDate > $1.scheduledDate }
            guard let newest = sorted.first else { continue }

            let title = newest.title
            // One hint per routine and week, and never a number of days (run 3, R3-01).
            guard let routineID = newest.routine?.id else { continue }
            let week = Calendar(identifier: .iso8601).dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
            let key = "forgotten_routine_\(routineID.uuidString)_\(week.yearForWeekOfYear ?? 0)w\(week.weekOfYear ?? 0)"

            var actions: [HintAction] = [.command("Erledigt", ["type": "completeOccurrence", "occurrenceID": newest.id.uuidString])]
            actions.append(.command("Auslassen", ["type": "skipOccurrences", "occurrenceIDs": sorted.map(\.id.uuidString)]))
            post(Hint(key: key, kind: .routine,
                      text: "„\(title)“ ist noch offen. Was soll damit passieren?",
                      actions: actions), modelContext: modelContext)
        }
    }

    // MARK: - Morning briefing (V2-S2)

    // These keys mirror the @AppStorage keys used in SettingsView — keep in sync.
    private static let briefingEnabledKey = "donna_briefing_enabled"
    private static let briefingTimeKey    = "donna_briefing_time"

    /// Generates today's morning briefing if it is enabled and the configured time has passed,
    /// and it has not already been generated today. Safe to call on every foreground / refresh.
    func generateMorningBriefingIfDue(modelContext: ModelContext, now: Date? = nil) {
        let now = now ?? clock()
        guard defaults.bool(forKey: Self.briefingEnabledKey) else { return }
        // Coming back after days away: the welcome instead of the briefing (run 3, R3-06).
        guard !ReturnFlow.isReturnDay(now: now, defaults: defaults) else { return }

        // Fall back to the SettingsView default (07:30) if the time was never persisted.
        let interval: Double
        if defaults.object(forKey: Self.briefingTimeKey) != nil {
            interval = defaults.double(forKey: Self.briefingTimeKey)
        } else {
            interval = BriefingTime.fallback
        }

        let cal = Calendar.current
        let briefingTime = Date(timeIntervalSinceReferenceDate: interval)
        guard let fireToday = cal.date(
            bySettingHour: cal.component(.hour, from: briefingTime),
            minute: cal.component(.minute, from: briefingTime),
            second: 0,
            of: now
        ), now >= fireToday else { return }

        generateMorningBriefing(modelContext: modelContext, now: now)
    }

    /// Builds the briefing text and posts it as an assistant ChatMessage via CommandHandler.
    /// Deduplicated so at most one briefing is created per calendar day.
    func generateMorningBriefing(modelContext: ModelContext, now: Date? = nil) {
        let now = now ?? clock()
        let dayKey = ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: now)).prefix(10)
        let storeKey = "briefing_generated_\(dayKey)"
        guard !defaults.bool(forKey: storeKey) else { return }

        var text = buildMorningBriefingText(modelContext: modelContext, referenceDate: now)
        // The task left from before carries its buttons with the briefing, and is named only once.
        let left = Self.leftOver(modelContext: modelContext, now: now, defaults: defaults).flatMap { text.contains($0.text) ? $0 : nil }
        if let place = Self.waitingPlace(modelContext: modelContext) { text += " \(place) wartet ein Hinweis." }
        let result = CommandHandler(modelContext: modelContext, now: { now })
            .execute(.postAssistantMessage(content: text, outputType: .interpretation, isBriefing: true, isLocalOnly: true,
                                           actionsJSON: left.flatMap { HintPayload(kind: .leftover, actions: $0.actions).json }))
        guard case .success = result else { return }
        defaults.set(true, forKey: storeKey)
        if let left { defaults.set(now.timeIntervalSince1970, forKey: Self.leftOverPrefix + left.taskID.uuidString) }
    }

    // MARK: - One task left from before (R2-13)

    static let leftOverPrefix = "leftover_named_"

    struct LeftOver {
        let taskID: UUID
        let text: String
        let actions: [HintAction]
    }

    /// After two days or more without a message from the user: the oldest open task whose day has
    /// passed, named calmly, once per task. No count, no „überfällig", nothing about what was missed.
    static func leftOver(modelContext: ModelContext, now: Date, defaults: UserDefaults = .standard) -> LeftOver? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let lastOwn = ((try? modelContext.fetch(FetchDescriptor<ChatMessage>())) ?? []).filter { $0.role == .user }.map(\.timestamp).max()
        guard lastOwn.map({ now.timeIntervalSince($0) >= 2 * 86_400 }) ?? true else { return nil }
        let left = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? [])
            .filter { $0.status == .open && ($0.dueDate ?? .distantFuture) < today && defaults.object(forKey: leftOverPrefix + $0.id.uuidString) == nil }
            .min { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
        guard let task = left, let tomorrow = cal.date(byAdding: .day, value: 1, to: today) else { return nil }
        let id = task.id.uuidString
        return LeftOver(
            taskID: task.id,
            text: "Noch offen ist „\(task.title)“. Heute erledigen oder auf einen anderen Tag legen?",
            actions: [
                .command("Für heute eintragen", ["type": "updateTask", "taskID": id, "dueDate": DateFormatter.isoDate.string(from: today)],
                         done: "„\(task.title)“ steht jetzt bei heute."),
                .command("Auf morgen legen", ["type": "updateTask", "taskID": id, "dueDate": DateFormatter.isoDate.string(from: tomorrow)],
                         done: "„\(task.title)“ steht jetzt bei morgen."),
                HintAction(label: "Aufgaben öffnen", effect: .open, value: AppTab.tasks.rawValue),
            ])
    }

    private static func waitingPlace(modelContext: ModelContext) -> String? {
        let waiting = ((try? modelContext.fetch(FetchDescriptor<ChatMessage>())) ?? []).first { $0.tabRaw != nil && HintPayload(message: $0) != nil }
        switch waiting?.tabRaw.flatMap(AppTab.init(rawValue:)) {
        case .calendar: return "Im Kalender"
        case .tasks:    return "Bei den Aufgaben"
        case .routines: return "Bei den Routinen"
        default:        return nil
        }
    }

    /// Composes the German briefing string. Pure and read-only — no persistence.
    func buildMorningBriefingText(modelContext: ModelContext, referenceDate: Date? = nil) -> String {
        let referenceDate = referenceDate ?? clock()
        let cal = Calendar.current
        if Self.isEvening(referenceDate, defaults: defaults) { return eveningText(modelContext: modelContext, referenceDate: referenceDate) }

        let events = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events)
            .filter { $0.occurs(on: referenceDate) }
            .sorted { $0.startTime < $1.startTime }

        let occurrences = (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []
        let openRoutines = occurrences.filter { cal.isDate($0.scheduledDate, inSameDayAs: referenceDate) && DayOverview.isListed($0) }

        let openTasks = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []).filter { $0.status == .open }
        let dueTasks = openTasks
            .filter { task in
                guard let due = task.dueDate else { return false }
                return cal.isDate(due, inSameDayAs: referenceDate)
            }

        let sleepWindows = (try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []
        let todaysWindow = sleepWindows.first { cal.isDate($0.date, inSameDayAs: referenceDate) }

        // The event named in the day-overview part below; used to avoid repeating its
        // name in the conflict sentence.
        let highlightedEventID = events.first?.id
        let conflictSentence = briefingConflictSentence(
            events: events,
            sleepWindows: sleepWindows,
            highlightedEventID: highlightedEventID
        )

        // By the time of day, and only what is still ahead (run 3, R3-05).
        let hour = cal.component(.hour, from: referenceDate)
        var parts: [String] = [hour < 11 ? "Guten Morgen." : hour < 18 ? "Hallo." : "Guten Abend."]

        // Termine, Sport und Lernen, fällige Aufgaben; danach, was sein muss
        parts.append(DayOverview.sentence(of: referenceDate, label: "Heute", events: events, occurrences: occurrences, tasks: openTasks, after: referenceDate))
        if let must = DayOverview.must(of: referenceDate, occurrences: occurrences) { parts.append(must) }

        // Geplantes Schlaffenster (nie „gemessen" — DONNA misst keinen Schlaf bis V2-S10)
        if let window = todaysWindow {
            let hours = Double(window.durationMinutes) / 60.0
            let hoursStr = String(format: "%.1f", hours).replacingOccurrences(of: ".", with: ",")
            parts.append("Dein geplantes Schlaffenster: \(hoursStr) h.")
        }

        // Genau eine Frage oder ein Vorschlag zum Schluss
        if let conflictSentence {
            parts.append(conflictSentence)
        } else if let left = Self.leftOver(modelContext: modelContext, now: referenceDate, defaults: defaults) {
            parts.append(left.text)
        } else if !openRoutines.isEmpty {
            parts.append("Soll ich dir helfen, mit einer Sache anzufangen?")
        } else if !dueTasks.isEmpty {
            parts.append("Womit möchtest du beginnen?")
        } else {
            parts.append("Was möchtest du heute planen?")
        }

        return parts.joined(separator: " ")
    }

    /// From the evening time on (default 20:30, also when the evening message is off) the day
    /// is over: an overview looks at tomorrow (R1-15). Until midnight only.
    static func isEvening(_ now: Date, defaults: UserDefaults = .standard) -> Bool {
        let cal = Calendar.current
        let interval = defaults.object(forKey: NotificationSettings.eveningTimeKey) != nil
            ? defaults.double(forKey: NotificationSettings.eveningTimeKey) : NotificationSettings.defaultEveningTime
        let evening = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSinceReferenceDate: interval))
        let start = (evening.hour ?? 20) * 60 + (evening.minute ?? 30)
        let minutes = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        return minutes >= start
    }

    /// Tomorrow, in the words of the day overview, for the evening.
    static func tomorrowSentence(modelContext: ModelContext, referenceDate: Date) -> String {
        let cal = Calendar.current
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: referenceDate)) else { return "" }
        return DayOverview.sentence(
            of: tomorrow, label: "Morgen",
            events: ((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events,
            occurrences: (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [],
            tasks: ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? []).filter { $0.status == .open })
    }

    private func eveningText(modelContext: ModelContext, referenceDate: Date) -> String {
        ["Guten Abend.", Self.tomorrowSentence(modelContext: modelContext, referenceDate: referenceDate),
         "Wenn dir für morgen noch etwas einfällt, schreib es mir."].joined(separator: " ")
    }

    /// Builds a specific German conflict sentence naming the overlapping events and their
    /// time ranges, or nil if there is no conflict. Returns exactly one sentence so the
    /// briefing keeps its "one question at the end" shape.
    ///
    /// Summarization: a single overlapping pair is named; with two or more distinct pairs it
    /// says "Mehrere Termine überschneiden sich, z. B. …" and names the first pair as an
    /// example. All-day / annual events are excluded — they are day markers, not real time
    /// conflicts, and would otherwise appear to overlap every timed event.
    ///
    /// If the first named event was already mentioned in the day overview
    /// (`highlightedEventID`), it is back-referenced ("Dabei …") instead of repeated.
    private func briefingConflictSentence(
        events: [CalendarEvent],
        sleepWindows: [SleepWindow],
        highlightedEventID: UUID?
    ) -> String? {
        let timed = events.filter { !$0.isAnnual && !$0.spansWholeDay }

        var pairs: [(CalendarEvent, CalendarEvent)] = []
        for i in 0..<timed.count {
            for j in (i + 1)..<timed.count {
                let a = timed[i], b = timed[j]
                if a.startTime < b.endTime && b.startTime < a.endTime {
                    pairs.append((a, b))
                }
            }
        }

        if let (a, b) = pairs.first {
            if pairs.count == 1 {
                // Single pair: back-reference the first event if it was just named.
                if a.id == highlightedEventID {
                    return "Dabei überschneidet sich das mit \(b.title) (\(timeRange(b))). Soll ich einen verschieben?"
                }
                return "\(a.title) (\(timeRange(a))) überschneidet sich mit \(b.title) (\(timeRange(b))). Soll ich einen verschieben?"
            }
            // Multiple pairs: name the first pair in full as an example.
            return "Mehrere Termine überschneiden sich, z. B. \(a.title) (\(timeRange(a))) und \(b.title) (\(timeRange(b))). Soll ich etwas verschieben?"
        }

        // No event-event overlap — surface a protected sleep-window violation if present.
        let protectedWindows = sleepWindows.filter { $0.isProtected }
        for event in timed {
            let result = conflictDetector.check(
                start: event.startTime,
                end: event.endTime,
                against: [],
                sleepWindows: protectedWindows,
                excludingEventId: event.id
            )
            if !result.blockedBySleepWindows.isEmpty {
                if event.id == highlightedEventID {
                    return "Dabei liegt das in deinem Schlaffenster. Soll ich einen anderen Zeitslot vorschlagen?"
                }
                return "\(event.title) (\(timeRange(event))) liegt in deinem Schlaffenster. Soll ich einen anderen Zeitslot vorschlagen?"
            }
        }

        return nil
    }

    private func timeRange(_ event: CalendarEvent) -> String {
        let start = Self.briefingTimeFormatter.string(from: event.startTime)
        let end = Self.briefingTimeFormatter.string(from: event.endTime)
        return "\(start)–\(end)"
    }

    private static let briefingTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "HH:mm"
        return f
    }()

    // MARK: - Deduplication

    /// Seen keys are stored in UserDefaults as `[key: firstSeen]` (seconds since 1970).
    /// Each entry is retained for `seenKeyRetention`; after that the key is pruned, so an
    /// issue that is *still* present (e.g. a routine left undone, a conflict nobody moved)
    /// is surfaced again instead of being silenced forever — and the store stops growing.
    private static let seenKeysStoreKey = "proactive_seen_keys_v2"
    private static let legacySeenKeysStoreKey = "proactive_seen_keys"
    private static let seenKeyRetention: TimeInterval = 7 * 24 * 3600

    /// Loads the seen-key map, migrating the legacy flat array (no timestamps) on first
    /// use and dropping entries older than the retention window.
    private func loadSeenKeys(now: Date? = nil) -> [String: Double] {
        let now = now ?? clock()
        var map = (defaults.dictionary(forKey: Self.seenKeysStoreKey) as? [String: Double]) ?? [:]

        if let legacy = defaults.stringArray(forKey: Self.legacySeenKeysStoreKey) {
            // Legacy entries have no timestamp; start their clock now so nothing that was
            // already shown re-fires immediately after the update.
            for key in legacy where map[key] == nil {
                map[key] = now.timeIntervalSince1970
            }
            defaults.removeObject(forKey: Self.legacySeenKeysStoreKey)
        }

        let cutoff = now.timeIntervalSince1970 - Self.seenKeyRetention
        map = map.filter { $0.value >= cutoff }
        defaults.set(map, forKey: Self.seenKeysStoreKey)
        return map
    }

    func markSeen(_ key: String) {
        var keys = loadSeenKeys()
        keys[key] = clock().timeIntervalSince1970
        defaults.set(keys, forKey: Self.seenKeysStoreKey)
    }

    /// Local only: the buttons say everything, so titles need not go to Gemini.
    @discardableResult
    func post(_ hint: Hint, modelContext: ModelContext) -> Bool {
        var keys = loadSeenKeys()
        guard keys[hint.key] == nil, !proposalBudgetUsed, hint.kind.isWanted(modelContext: modelContext, defaults: defaults) else { return false }

        let result = CommandHandler(modelContext: modelContext, now: clock).execute(.postAssistantMessage(
            content: hint.text, outputType: .proposal, isLocalOnly: true,
            actionsJSON: HintPayload(kind: hint.kind, actions: hint.actions, day: hint.day, entries: hint.entries).json, tab: hint.tab?.rawValue))
        guard case .success = result else { return false }

        keys[hint.key] = clock().timeIntervalSince1970
        defaults.set(keys, forKey: Self.seenKeysStoreKey)
        proposalBudgetUsed = true
        return true
    }
}
