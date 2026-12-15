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
        proposalBudgetUsed = ((try? modelContext.fetch(FetchDescriptor<ChatMessage>())) ?? [])
            .contains { $0.role == .assistant && $0.outputType == .proposal && !$0.isRead }
        let patterns = runLearningCycle(modelContext: modelContext)
        detectCalendarConflicts(modelContext: modelContext)
        detectSleepDeficitStreak(sleep: patterns.sleep, modelContext: modelContext)
        detectForgottenRoutines(modelContext: modelContext)
        detectRecoveryPattern(modelContext: modelContext)
        detectSomedayStack(modelContext: modelContext)
        detectRepeatedEvents(modelContext: modelContext)
        postNightNoteIfLate(modelContext: modelContext)
        reaskUnansweredQuestion(modelContext: modelContext)
    }

    // MARK: - Context memory: re-ask once (V2-S3)

    private static let reaskedKey = "reasked_question_ids"
    static let reaskPrefix = "Kurz nachgefragt: "

    /// If the conversation ended on a DONNA question the user never answered, ask it
    /// once more after 24 hours, lightly reworded — then never again (spec V2-S3).
    /// Posted as a clarification, so the user's reply flows into the normal
    /// clarification-answer path of the assistant client.
    private func reaskUnansweredQuestion(modelContext: ModelContext, now: Date = Date()) {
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

        var asked = Set(UserDefaults.standard.stringArray(forKey: Self.reaskedKey) ?? [])
        guard !asked.contains(last.id.uuidString) else { return }

        let result = CommandHandler(modelContext: modelContext).execute(.postAssistantMessage(
            content: Self.reaskPrefix + last.content,
            outputType: .clarification
        ))
        if case .success = result {
            asked.insert(last.id.uuidString)
            UserDefaults.standard.set(Array(asked), forKey: Self.reaskedKey)
        }
    }

    // MARK: - Repeated one-off events → series (V2-S5)

    private static let askedPatternsKey = "pattern_series_asked"

    /// The same event title on the same weekday at the same hour 3+ times in the last six
    /// weeks, entered as one-offs → ask once whether it should become a series.
    private func detectRepeatedEvents(modelContext: ModelContext, now: Date = Date()) {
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

        var asked = Set(UserDefaults.standard.stringArray(forKey: Self.askedPatternsKey) ?? [])
        for (pattern, matches) in groups where matches.count >= 3 {
            // Distinct weeks only — three entries on one day are not a weekly habit.
            let weeks = Set(matches.map { cal.component(.weekOfYear, from: $0.startTime) })
            guard weeks.count >= 3 else { continue }
            let key = "\(pattern.title)|\(pattern.weekday)|\(pattern.hour)"
            guard !asked.contains(key), let sample = matches.max(by: { $0.startTime < $1.startTime }) else { continue }

            let weekday = Self.weekdayName(sample.startTime)
            let time = Self.briefingTimeFormatter.string(from: sample.startTime)
            let content = "Du trägst „\(sample.title)“ jede Woche \(weekday)s ein. Soll ich das als Serientermin anlegen? Sag einfach: „Jeden \(weekday.capitalized) \(time) Uhr \(sample.title)“."
            let result = CommandHandler(modelContext: modelContext)
                .execute(.postAssistantMessage(content: content, outputType: .proposal))
            if case .success = result {
                asked.insert(key)   // asked once — never again (spec V2-S5)
            }
        }
        UserDefaults.standard.set(Array(asked), forKey: Self.askedPatternsKey)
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
    private func postNightNoteIfLate(modelContext: ModelContext, now: Date = Date()) {
        let hour = Calendar.current.component(.hour, from: now)
        guard hour >= 22 || hour < 5,
              !UserDefaults.standard.bool(forKey: Self.nightNoteKey) else { return }
        let result = CommandHandler(modelContext: modelContext).execute(.postAssistantMessage(
            content: "Es ist spät. Du kannst mir auch morgen früh sagen, was du planst.",
            outputType: .interpretation
        ))
        if case .success = result {
            UserDefaults.standard.set(true, forKey: Self.nightNoteKey)
        }
    }

    // MARK: - Someday stack (V2-S6)

    /// Once a week: if undated tasks have been waiting for a week or more, ask gently
    /// whether one of them is due now. Never on a recovery day.
    private func detectSomedayStack(modelContext: ModelContext, now: Date = Date()) {
        let prefs = (try? modelContext.fetch(FetchDescriptor<Preference>())) ?? []
        guard !prefs.contains(where: { $0.key == CommandHandler.recoveryKey(for: now) }) else { return }

        let waiting = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? [])
            .filter(TaskListView.isSomeday)
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: now) ?? now
        guard waiting.contains(where: { $0.createdAt < weekAgo }) else { return }

        let content = waiting.count == 1
            ? "Du hast eine Sache im Wartestapel: „\(waiting[0].title)“. Ist die jetzt dran?"
            : "Du hast \(waiting.count) Dinge im Wartestapel. Ist eins davon jetzt dran?"
        createProposalIfNew(
            key: "someday_stack_" + Self.weeklySummaryStoreKey(for: now),
            content: content,
            modelContext: modelContext
        )
    }

    // MARK: - Recovery pattern (V2-S3)

    /// 3+ recovery days within 14 days → ask once whether DONNA should plan less overall.
    /// Deduplicated per ISO week via seenKeys, so it surfaces at most weekly.
    private func detectRecoveryPattern(modelContext: ModelContext, now: Date = Date()) {
        let cutoff = Calendar.current.date(byAdding: .day, value: -14, to: now) ?? now
        let prefix = CommandHandler.recoveryKeyPrefix
        let recent = ((try? modelContext.fetch(FetchDescriptor<Preference>())) ?? [])
            .filter { $0.key.hasPrefix(prefix) }
            .compactMap { DateFormatter.isoDate.date(from: String($0.key.dropFirst(prefix.count))) }
            .filter { $0 >= cutoff && $0 <= now }
        guard recent.count >= 3 else { return }

        createProposalIfNew(
            key: "recovery_pattern_" + Self.weeklySummaryStoreKey(for: now),
            content: "Ich habe bemerkt, dass du in den letzten zwei Wochen öfter erschöpft warst. Soll ich generell weniger planen?",
            modelContext: modelContext
        )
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
    private func detectCalendarConflicts(modelContext: ModelContext, now: Date = Date()) {
        let horizon = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now
        let events = ((try? modelContext.fetch(
            FetchDescriptor<CalendarEvent>(sortBy: [SortDescriptor(\.startTime)])
        )) ?? []).filter { $0.startTime > now && $0.startTime < horizon && !$0.isAnnual && !$0.spansWholeDay }

        var pairs: [(CalendarEvent, CalendarEvent)] = []
        for i in 0..<events.count {
            for j in (i + 1)..<events.count {
                let a = events[i], b = events[j]
                if a.startTime < b.endTime && b.startTime < a.endTime { pairs.append((a, b)) }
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
        createProposalIfNew(
            key: keys.joined(separator: "|"),
            content: "„\(a.title)“ und „\(b.title)“ überschneiden sich am \(fmt.string(from: a.startTime))\(extra). Soll ich einen davon verschieben?",
            modelContext: modelContext
        )
    }

    // MARK: - Sleep deficit streak detection

    private func detectSleepDeficitStreak(sleep: SleepPatternData?, modelContext: ModelContext) {
        guard let sleep, sleep.recentDeficitStreak >= 3 else { return }

        let dayKey = ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: Date())).prefix(10)
        let key = "sleep_deficit_streak_\(dayKey)"
        createProposalIfNew(
            key: key,
            content: "Du schläfst seit \(sleep.recentDeficitStreak) Tagen in Folge weniger als 6 Stunden. Möchtest du dein Schlaffenster anpassen oder eine Erinnerung einrichten?",
            modelContext: modelContext
        )
    }

    // MARK: - Forgotten routine detection

    private func detectForgottenRoutines(modelContext: ModelContext) {
        let now = Date()
        let occurrences = (try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []

        let forgotten = occurrences.filter {
            $0.status == .scheduled && $0.scheduledDate < (NotificationPlanner.hasTime($0) ? now : Calendar.current.startOfDay(for: now))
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

            let title = newest.routine?.title ?? "Routine"
            let extraDays = sorted.count - 1
            let suffix: String
            switch extraDays {
            case 0:  suffix = ""
            case 1:  suffix = " (und 1 weiterer Tag)"
            default: suffix = " (und \(extraDays) weitere Tage)"
            }

            // The key spans the whole group, so the count cannot re-fire on the next scan.
            let key = "forgotten_routine_" + sorted
                .map { $0.id.uuidString }
                .sorted()
                .joined(separator: "_")

            createProposalIfNew(
                key: key,
                content: "Die Routine \"\(title)\" wurde zum geplanten Zeitpunkt nicht erledigt\(suffix). Möchtest du sie nachholen, überspringen oder neu planen?",
                modelContext: modelContext
            )
        }
    }

    // MARK: - Morning briefing (V2-S2)

    // These keys mirror the @AppStorage keys used in SettingsView — keep in sync.
    private static let briefingEnabledKey = "donna_briefing_enabled"
    private static let briefingTimeKey    = "donna_briefing_time"

    /// Generates today's morning briefing if it is enabled and the configured time has passed,
    /// and it has not already been generated today. Safe to call on every foreground / refresh.
    func generateMorningBriefingIfDue(modelContext: ModelContext, now: Date = Date()) {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Self.briefingEnabledKey) else { return }

        // Fall back to the SettingsView default (07:30) if the time was never persisted.
        let interval: Double
        if defaults.object(forKey: Self.briefingTimeKey) != nil {
            interval = defaults.double(forKey: Self.briefingTimeKey)
        } else {
            var c = DateComponents(); c.hour = 7; c.minute = 30
            interval = Calendar.current.date(from: c)?.timeIntervalSinceReferenceDate ?? 0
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
    func generateMorningBriefing(modelContext: ModelContext, now: Date = Date()) {
        let dayKey = ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: now)).prefix(10)
        let storeKey = "briefing_generated_\(dayKey)"
        guard !UserDefaults.standard.bool(forKey: storeKey) else { return }

        let text = buildMorningBriefingText(modelContext: modelContext, referenceDate: now)
        let result = CommandHandler(modelContext: modelContext)
            .execute(.postAssistantMessage(content: text, outputType: .interpretation, isBriefing: true, isLocalOnly: true))
        guard case .success = result else { return }
        UserDefaults.standard.set(true, forKey: storeKey)
    }

    /// Composes the German briefing string. Pure and read-only — no persistence.
    func buildMorningBriefingText(modelContext: ModelContext, referenceDate: Date = Date()) -> String {
        let cal = Calendar.current

        let events = ((try? modelContext.fetch(
            FetchDescriptor<CalendarEvent>(sortBy: [SortDescriptor(\.startTime)])
        )) ?? []).filter { $0.occurs(on: referenceDate) }

        let openRoutines = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? [])
            .filter { cal.isDate($0.scheduledDate, inSameDayAs: referenceDate) && $0.status == .scheduled }

        let dueTasks = ((try? modelContext.fetch(FetchDescriptor<DONNATask>())) ?? [])
            .filter { $0.status == .open }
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

        var parts: [String] = ["Guten Morgen."]

        // Termine
        if events.isEmpty {
            parts.append("Heute stehen keine Termine an.")
        } else {
            let first = events[0]
            let descriptor = first.isAnnual
                ? "\(first.title) (ganztägig)"
                : "\(first.title) um \(Self.briefingTimeFormatter.string(from: first.startTime)) Uhr"
            if events.count == 1 {
                parts.append("Heute: ein Termin – \(descriptor).")
            } else {
                parts.append("Heute: \(events.count) Termine, zuerst \(descriptor).")
            }
        }

        // Offene Routinen
        if !openRoutines.isEmpty {
            let titles = openRoutines.compactMap { $0.routine?.title }
            if titles.isEmpty {
                parts.append("\(openRoutines.count) Routinen sind noch offen.")
            } else {
                parts.append("Offene Routinen: \(titles.joined(separator: ", ")).")
            }
        }

        // Fällige Aufgaben
        if !dueTasks.isEmpty {
            parts.append(dueTasks.count == 1
                ? "Eine Aufgabe ist heute fällig."
                : "\(dueTasks.count) Aufgaben sind heute fällig.")
        }

        // Geplantes Schlaffenster (nie „gemessen" — DONNA misst keinen Schlaf bis V2-S10)
        if let window = todaysWindow {
            let hours = Double(window.durationMinutes) / 60.0
            let hoursStr = String(format: "%.1f", hours).replacingOccurrences(of: ".", with: ",")
            parts.append("Dein geplantes Schlaffenster: \(hoursStr) h.")
        }

        // Genau eine Frage oder ein Vorschlag zum Schluss
        if let conflictSentence {
            parts.append(conflictSentence)
        } else if !openRoutines.isEmpty {
            parts.append("Soll ich dir helfen, mit einer Sache anzufangen?")
        } else if !dueTasks.isEmpty {
            parts.append("Womit möchtest du beginnen?")
        } else {
            parts.append("Was möchtest du heute planen?")
        }

        return parts.joined(separator: " ")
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
        let timed = events.filter { !$0.isAnnual }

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
    private func loadSeenKeys(now: Date = Date()) -> [String: Double] {
        let defaults = UserDefaults.standard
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

    private func createProposalIfNew(key: String, content: String, modelContext: ModelContext) {
        var keys = loadSeenKeys()
        guard keys[key] == nil, !proposalBudgetUsed else { return }

        let result = CommandHandler(modelContext: modelContext)
            .execute(.postAssistantMessage(content: content, outputType: .proposal))
        guard case .success = result else { return }

        keys[key] = Date().timeIntervalSince1970
        UserDefaults.standard.set(keys, forKey: Self.seenKeysStoreKey)
        proposalBudgetUsed = true
    }
}
