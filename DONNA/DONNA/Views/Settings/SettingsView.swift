import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext

    @State private var apiKeyDraft = ""
    @State private var maskedKey: String?
    @State private var showDeleteKeyConfirmation = false
    @State private var showClearChatConfirmation = false
    #if DEBUG
    @State private var briefingKeyCleared = false
    @State private var weeklySummaryPosted = false
    #endif

    @AppStorage("donna_science_sport")    private var scienceSport    = true
    @AppStorage("donna_science_sleep")    private var scienceSleep    = true
    @AppStorage("donna_science_learning") private var scienceLearning = true
    @AppStorage("donna_science_general")  private var scienceGeneral  = true

    @AppStorage("donna_briefing_enabled") private var briefingEnabled = false
    @AppStorage("donna_briefing_time")    private var briefingTimeInterval = BriefingTime.fallback

    @AppStorage(ProactiveMonitor.weeklySummaryEnabledKey) private var weeklySummaryEnabled = true
    @AppStorage(ProactiveMonitor.weeklySummaryTimeKey) private var weeklySummaryTimeInterval: Double = ProactiveMonitor.defaultWeeklySummaryTime

    @AppStorage(NotificationSettings.eveningEnabledKey) private var eveningEnabled = true
    @AppStorage(NotificationSettings.eveningTimeKey) private var eveningTimeInterval: Double = NotificationSettings.defaultEveningTime
    @AppStorage(NotificationSettings.followUpEnabledKey) private var followUpEnabled = true

    private var eveningTime: Binding<Date> {
        Binding(
            get: { Date(timeIntervalSinceReferenceDate: eveningTimeInterval) },
            set: { eveningTimeInterval = $0.timeIntervalSinceReferenceDate }
        )
    }

    private var weeklySummaryTime: Binding<Date> {
        Binding(
            get: { Date(timeIntervalSinceReferenceDate: weeklySummaryTimeInterval) },
            set: { weeklySummaryTimeInterval = $0.timeIntervalSinceReferenceDate }
        )
    }

    private var briefingTime: Binding<Date> {
        Binding(
            get: { Date(timeIntervalSinceReferenceDate: briefingTimeInterval) },
            set: { briefingTimeInterval = $0.timeIntervalSinceReferenceDate }
        )
    }

    @State private var showsSports = false
    @AppStorage(LiveActivities.key) private var showsCountdown = true
    @AppStorage(NightDimming.key) private var dimsAtNight = true
    private static let keychainKey = "donna_gemini_api_key"

    var body: some View {
        NavigationStack {
            Form {
                // What is changed often comes first, then what is set up once.
                SleepSettingsSection()
                ExternalCalendarsSection()
                mitteilungenSection
                erscheinungsbildSection
                apiKeySection
                learnedProfileSection
                wissenschaftSection
                BackupSettingsSection()
                datenschutzSection
                #if DEBUG
                if UserDefaults.standard.bool(forKey: "donna_debug") { debugSection }
                #endif
            }
            // Grouped cards: clear sections on the Mac (the default macOS form packs labels
            // into a column and slid under the toolbar) and on the iPhone alike.
            .donnaForm()
            .donnaTitle("Einstellungen")
        }
        .onAppear(perform: refreshMaskedKey)
    }

    // MARK: - Lernprofil

    private var learnedProfileSection: some View {
        Section {
            NavigationLink {
                LearnedProfileView()
            } label: {
                Label("Was DONNA weiß", systemImage: "brain.head.profile")
                    .foregroundStyle(DS.Colors.textPrimary)
            }
            NavigationLink {
                StorageDashboardView()
            } label: {
                Label("Speicher", systemImage: "internaldrive")
                    .foregroundStyle(DS.Colors.textPrimary)
            }
        } header: {
            DonnaSectionHeader("Dein Profil")
        }
        .listRowBackground(DS.Colors.backgroundSecondary)
    }

    // MARK: - Wissenschaftliche Regeln

    private var wissenschaftSection: some View {
        Section {
            Toggle(isOn: $scienceSport) {
                Label("Erholung nach Sport", systemImage: "figure.run")
                    .foregroundStyle(DS.Colors.textPrimary)
            }
            .tint(DS.Colors.warmAccent)
            .toggleStyle(.switch)
            if scienceSport {
                Button { showsSports = true } label: { SettingsAction("Eigene Sportarten", icon: "plus.circle") }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showsSports) { SportTypesSheet() }
            }
            Toggle(isOn: $scienceSleep) {
                Label("Genug Schlafzeit", systemImage: "moon.zzz")
                    .foregroundStyle(DS.Colors.textPrimary)
            }
            .tint(DS.Colors.warmAccent)
            .toggleStyle(.switch)
            Toggle(isOn: $scienceLearning) {
                Label("Pausen beim Lernen", systemImage: "book")
                    .foregroundStyle(DS.Colors.textPrimary)
            }
            .tint(DS.Colors.warmAccent)
            .toggleStyle(.switch)
            Toggle(isOn: $scienceGeneral) {
                Label("Volle Tage und Abende", systemImage: "calendar.badge.exclamationmark")
                    .foregroundStyle(DS.Colors.textPrimary)
            }
            .tint(DS.Colors.warmAccent)
            .toggleStyle(.switch)
        } header: {
            DonnaSectionHeader("Hinweise von DONNA")
        } footer: {
            Text("DONNA schaut auf deinen Plan und meldet sich höchstens mit einem Hinweis auf einmal. Lehnst du eine Art dreimal ab, fragt sie, ob sie damit aufhören soll.")
                .foregroundStyle(DS.Colors.textTertiary)
        }
        .listRowBackground(DS.Colors.backgroundSecondary)
    }

    // MARK: - Datenschutz

    private var datenschutzSection: some View {
        Section {
            Button { showClearChatConfirmation = true } label: {
                SettingsAction("Chat-Verlauf löschen", icon: "trash", color: DS.Colors.destructive)
            }
            .buttonStyle(.plain)
            .confirmationDialog(
                "Chat-Verlauf löschen?",
                isPresented: $showClearChatConfirmation,
                titleVisibility: .visible
            ) {
                Button("Löschen", role: .destructive, action: clearChatHistory)
            } message: {
                Text("Alle Chatnachrichten werden unwiderruflich gelöscht. DONNAs Lernprofil bleibt erhalten.")
            }
        } header: {
            DonnaSectionHeader("Datenschutz")
        } footer: {
            Text("An Gemini gehen Nachrichten, die DONNA nicht selbst versteht, im Wortlaut, dazu der letzte Chatverlauf, die Zeiten deiner nächsten 12 Stunden ohne Titel, deine Schlafzeiten und die Arten deiner Routinen. Gespeicherte Orte gehen nicht mit. Ortsvorschläge beim Tippen kommen von Apple Karten. Briefings, Übersichten, Check-ins und Notizen bleiben auf dem Gerät.")
                .foregroundStyle(DS.Colors.textTertiary)
        }
        .listRowBackground(DS.Colors.backgroundSecondary)
    }

    private func clearChatHistory() {
        _ = CommandHandler(modelContext: modelContext).execute(.clearChatHistory)
    }

    // MARK: - Mitteilungen

    private var mitteilungenSection: some View {
        Section {
            NotificationStatusRow()
            Toggle(isOn: $briefingEnabled) { Label("Morgenbriefing", systemImage: "sun.max") }
                .onChange(of: briefingEnabled) { _, enabled in handleBriefingEnabledChange(enabled) }
                .onChange(of: briefingTimeInterval) { _, _ in handleBriefingTimeChange() }
            if briefingEnabled { timeRow("Morgens um", briefingTime) }
            Toggle(isOn: $eveningEnabled) { Label("Abendrückblick", systemImage: "moon.stars") }
                .onChange(of: eveningEnabled) { _, enabled in
                    handleNotificationToggle(enabled) { eveningEnabled = false }
                }
                .onChange(of: eveningTimeInterval) { _, _ in
                    if eveningEnabled { rescheduleNotifications() }
                }
            if eveningEnabled { timeRow("Abends um", eveningTime) }
            Toggle(isOn: $weeklySummaryEnabled) { Label("Wochenrückblick", systemImage: "calendar") }
                .onChange(of: weeklySummaryEnabled) { _, enabled in handleWeeklySummaryEnabledChange(enabled) }
                .onChange(of: weeklySummaryTimeInterval) { _, _ in
                    guard weeklySummaryEnabled else { return }
                    NotificationScheduler.shared.scheduleWeeklySummary(at: weeklySummaryTime.wrappedValue)
                }
            if weeklySummaryEnabled { timeRow("Sonntags um", weeklySummaryTime) }
            #if os(iOS)
            Toggle(isOn: $showsCountdown) { Label("Countdown vor Terminen", systemImage: "timer") }
                .onChange(of: showsCountdown) { _, _ in WidgetBridge.refresh(modelContext: modelContext) }
            #endif
            Toggle(isOn: $followUpEnabled) { Label("Nach Routinen fragen", systemImage: "arrow.clockwise") }
                .onChange(of: followUpEnabled) { _, enabled in
                    handleNotificationToggle(enabled) { followUpEnabled = false }
                }
        } header: {
            DonnaSectionHeader("Mitteilungen")
        } footer: {
            Text("Vor Terminen, Routinen mit Uhrzeit und fälligen Aufgaben erinnert DONNA immer. Nach jeder Routine mit Uhrzeit wird einmal gefragt, nie zwischen 22 und 7 Uhr. Was offen bleibt, kommt im Abendrückblick.")
                .foregroundStyle(DS.Colors.textTertiary)
        }
        .listRowBackground(DS.Colors.backgroundSecondary)
    }

    private func timeRow(_ label: String, _ time: Binding<Date>) -> some View {
        DatePicker(label, selection: time, displayedComponents: .hourAndMinute)
            .foregroundStyle(DS.Colors.textSecondary)
    }

    private func handleBriefingEnabledChange(_ enabled: Bool) {
        guard enabled else {
            rescheduleNotifications()
            return
        }
        // Persist the (possibly still-default) time so the app-launch / background path reads a real value.
        briefingTimeInterval = briefingTime.wrappedValue.timeIntervalSinceReferenceDate
        Swift.Task {
            let granted = await NotificationScheduler.shared.requestPermission()
            await MainActor.run {
                if granted {
                    rescheduleNotifications()
                } else {
                    briefingEnabled = false
                }
            }
        }
    }

    private func rescheduleNotifications() {
        NotificationScheduler.shared.rescheduleAll(modelContext: modelContext)
    }

    /// These settings are notifications only, so without permission the toggle goes back off.
    private func handleNotificationToggle(_ enabled: Bool, revert: @escaping @MainActor () -> Void) {
        guard enabled else {
            rescheduleNotifications()
            return
        }
        Swift.Task { @MainActor in
            if await NotificationScheduler.shared.requestPermission() {
                rescheduleNotifications()
            } else {
                revert()
            }
        }
    }

    // MARK: - Erscheinungsbild

    private var erscheinungsbildSection: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 12)], spacing: 12) {
                ForEach(DONNATheme.allCases) { theme in
                    let isOn = theme == ThemeStore.shared.theme
                    Button {
                        withAnimation(DS.animation) { ThemeStore.shared.select(theme) }
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                Circle().fill(theme.surface)
                                Circle().fill(theme.accent).padding(9)
                                if isOn {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(DS.Colors.onAccent)
                                }
                            }
                            .frame(width: 44, height: 44)
                            .overlay(Circle().stroke(isOn ? theme.accent : Color.clear, lineWidth: 2).padding(-3))
                            Text(theme.name)
                                .font(.caption)
                                .foregroundStyle(isOn ? DS.Colors.textPrimary : DS.Colors.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Farbthema \(theme.name)")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
            Toggle(isOn: $dimsAtNight) { Label("Abends dunkler", systemImage: "moon") }
        } header: {
            DonnaSectionHeader("Erscheinungsbild")
        } footer: {
            Text("Färbt Akzente und Flächen in ganz DONNA. Ab 22 Uhr und in deiner Schlafzeit werden die Farben ruhiger.")
                .foregroundStyle(DS.Colors.textTertiary)
        }
        .listRowBackground(DS.Colors.backgroundSecondary)
    }

    private func handleWeeklySummaryEnabledChange(_ enabled: Bool) {
        guard enabled else {
            NotificationScheduler.shared.cancelWeeklySummary()
            return
        }
        weeklySummaryTimeInterval = weeklySummaryTime.wrappedValue.timeIntervalSinceReferenceDate
        Swift.Task {
            // The in-app summary works without permission; only the nudge needs it.
            if await NotificationScheduler.shared.requestPermission() {
                await MainActor.run {
                    NotificationScheduler.shared.scheduleWeeklySummary(at: weeklySummaryTime.wrappedValue)
                }
            }
        }
    }

    private func handleBriefingTimeChange() {
        guard briefingEnabled else { return }
        rescheduleNotifications()
    }

    // MARK: - Debug (DEBUG builds only)

    #if DEBUG
    private var debugSection: some View {
        Section {
            Button {
                clearTodaysBriefingKey()
            } label: {
                Label(briefingKeyCleared ? "Briefing-Sperre gelöscht ✓" : "Heutiges Briefing zurücksetzen",
                      systemImage: "arrow.counterclockwise")
                    .foregroundStyle(DS.Colors.warmAccent)
            }
            Button {
                postWeeklySummaryNow()
            } label: {
                Label(weeklySummaryPosted ? "Wochenrückblick gepostet ✓" : "Wochenrückblick jetzt erzeugen",
                      systemImage: "calendar.badge.clock")
                    .foregroundStyle(DS.Colors.warmAccent)
            }
        } header: {
            DonnaSectionHeader("Debug")
        } footer: {
            Text("Löscht die Tagessperre, damit das Morgenbriefing beim nächsten App-Start neu erzeugt wird. Nur in DEBUG-Builds sichtbar.")
                .foregroundStyle(DS.Colors.textTertiary)
        }
        .listRowBackground(DS.Colors.backgroundSecondary)
    }

    private func postWeeklySummaryNow() {
        UserDefaults.standard.removeObject(forKey: ProactiveMonitor.weeklySummaryStoreKey(for: Date()))
        ProactiveMonitor().generateWeeklySummary(modelContext: modelContext)
        weeklySummaryPosted = true
    }

    private func clearTodaysBriefingKey() {
        // Mirrors the dedup key in ProactiveMonitor.generateMorningBriefing.
        let dayKey = ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: Date())).prefix(10)
        UserDefaults.standard.removeObject(forKey: "briefing_generated_\(dayKey)")
        briefingKeyCleared = true
    }
    #endif

    // MARK: - API Key

    private var apiKeySection: some View {
        Section {
            if let masked = maskedKey {
                HStack {
                    Image(systemName: "key.fill")
                        .foregroundStyle(DS.Colors.textTertiary)
                    Text(masked)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(DS.Colors.textSecondary)
                    Spacer()
                    Button("Löschen") { showDeleteKeyConfirmation = true }
                        .buttonStyle(.donna(.destructive))
                }
                .confirmationDialog(
                    "API-Schlüssel löschen?",
                    isPresented: $showDeleteKeyConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Löschen", role: .destructive, action: deleteKey)
                } message: {
                    Text("DONNA kann danach keine KI-Antworten mehr geben.")
                }
            }

            TextField(maskedKey == nil ? "API-Schlüssel einfügen" : "Neuen API-Schlüssel einfügen", text: $apiKeyDraft)
                .labelsHidden()
                .textFieldStyle(.plain)
                #if os(iOS)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                #endif

            if !apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("Schlüssel speichern") { saveKey() }.buttonStyle(.donna)
            }

        } header: {
            DonnaSectionHeader("KI-Verbindung (Gemini)")
        } footer: {
            Text("Den kostenlosen API-Schlüssel erhältst du unter aistudio.google.com. Er liegt nur im Schlüsselbund dieses Geräts.")
                .foregroundStyle(DS.Colors.textTertiary)
        }
        .listRowBackground(DS.Colors.backgroundSecondary)
    }

    // MARK: - Helpers

    private func saveKey() {
        let trimmed = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        KeychainHelper.save(key: Self.keychainKey, value: trimmed)
        apiKeyDraft = ""
        refreshMaskedKey()
    }

    private func deleteKey() {
        KeychainHelper.delete(key: Self.keychainKey)
        maskedKey = nil
        apiKeyDraft = ""
    }

    private func refreshMaskedKey() {
        guard let key = KeychainHelper.load(key: Self.keychainKey), !key.isEmpty else {
            maskedKey = nil
            return
        }
        maskedKey = "••••••\(key.suffix(4))"
    }
}

#Preview {
    SettingsView()
}
