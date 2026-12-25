import SwiftUI
import SwiftData

struct LearnedProfileView: View {

    @Query private var profiles: [LearnedProfile]
    @Query private var preferences: [Preference]
    @Environment(\.modelContext) private var modelContext

    @State private var showResetConfirmation = false
    @State private var showsSports = false

    @AppStorage("donna_science_sport")    private var scienceSport    = true
    @AppStorage("donna_science_sleep")    private var scienceSleep    = true
    @AppStorage("donna_science_learning") private var scienceLearning = true
    @AppStorage("donna_science_general")  private var scienceGeneral  = true

    private var profile: LearnedProfile? { profiles.first }

    /// Markers that only say „already suggested" and the retired language choice.
    private static let internalKeys = ["cooldown_", SkyReward.keyPrefix, SkyReward.lightPrefix, SkyReward.layoutKey, MemoryNote.keyPrefix, "someday_stack_", "recovery_pattern_", "app_language"]

    /// Everything else is shown, so nothing is remembered in secret.
    private var displayedPreferences: [Preference] {
        preferences
            .filter { pref in !Self.internalKeys.contains { pref.key.hasPrefix($0) } }
            .sorted { $0.createdAt < $1.createdAt }
    }

    private var notes: [MemoryNote] {
        preferences.compactMap(MemoryNote.init).sorted { $0.date > $1.date }
    }

    var body: some View {
        Form {
            Group {
                profileSummarySection
                memorySection
                preferencesSection
                hintsSection
                resetSection
            }
            .listRowBackground(DS.Colors.backgroundSecondary)
        }
        .donnaForm()
        .donnaTitle("Was DONNA weiß")
        .confirmationDialog(
            "Beobachtetes löschen?",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Löschen", role: .destructive, action: deleteObservedPreferences)
        } message: {
            Text("Deine eigenen Angaben bleiben erhalten.")
        }
    }

    // MARK: - Sections

    private var profileSummarySection: some View {
        Section {
            if let profile {
                profileRows(for: profile)
            } else {
                Text("Noch nichts. Das füllt sich, während du DONNA benutzt.")
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        } header: {
            DonnaSectionHeader("Gelernt")
        }
    }

    @ViewBuilder
    private func profileRows(for profile: LearnedProfile) -> some View {
        if let bedtime = profile.avgBedtime {
            LabeledContent("Ø Schlafenszeit") {
                Text(bedtime, format: .dateTime.hour().minute())
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
        if let duration = profile.avgSleepDuration {
            LabeledContent("Ø Schlafdauer") {
                Text(String(format: "%.1f Std.", duration))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
        LabeledContent("Schlaftrend") {
            Text(profile.sleepTrend.localizedName)
                .foregroundStyle(profile.sleepTrend.trendColor)
        }
        if let start = profile.productiveHoursStart, let end = profile.productiveHoursEnd {
            LabeledContent("Produktive Stunden") {
                Text("\(start):00 – \(end):00")
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
        if let weekday = FocusTime.learnedWeekday(modelContext: modelContext) {
            LabeledContent("Produktivster Tag") {
                Text(["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"][weekday - 1])
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
        if let sport = profile.avgSportPerWeek {
            LabeledContent("Ø Sport / Woche") {
                Text(String(format: "%.1f Einheiten", sport))
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
        LabeledContent("Datenpunkte") {
            Text("\(profile.totalDataPoints)")
                .foregroundStyle(DS.Colors.textSecondary)
        }
        LabeledContent("Zuletzt aktualisiert") {
            Text(profile.lastUpdated, style: .relative)
                .foregroundStyle(DS.Colors.textSecondary)
        }
    }

    /// B5: what the user let DONNA remember after a check-in. A visible button per row,
    /// because swipe-to-delete is easy to miss on the Mac.
    private var memorySection: some View {
        Section {
            if notes.isEmpty {
                Text("Noch nichts gemerkt.")
                    .foregroundStyle(DS.Colors.textSecondary)
            } else {
                ForEach(notes) { note in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(note.text)
                            Text(note.date.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption2)
                                .foregroundStyle(DS.Colors.textTertiary)
                        }
                        Spacer()
                        Button {
                            _ = CommandHandler(modelContext: modelContext).execute(.deleteLearnedItem(key: note.key))
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(DS.Colors.destructive)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Notiz löschen")
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            DonnaSectionHeader("Gemerkt")
        } footer: {
            Text("DONNA merkt sich nur, was du im Check-in bestätigst oder ihr aufträgst, zum Beispiel mit „Merk dir, dass …“. Die Notizen bleiben auf dem Gerät und gehen nicht an Gemini.")
                .foregroundStyle(DS.Colors.textTertiary)
        }
    }

    private var preferencesSection: some View {
        Section {
            if displayedPreferences.isEmpty {
                Text("Noch nichts gespeichert.")
                    .foregroundStyle(DS.Colors.textSecondary)
            } else {
                ForEach(displayedPreferences) { preference in
                    PreferenceRow(preference: preference)
                }
                .onDelete(perform: deletePreferences)
            }
        } header: {
            DonnaSectionHeader("Deine Angaben")
        }
    }

    /// Which kinds of hints DONNA gives. Moved here from the settings page (R3-27).
    private var hintsSection: some View {
        Section {
            Toggle(isOn: $scienceSport) {
                Label("Erholung nach Sport", systemImage: "figure.run")
                    .foregroundStyle(DS.Colors.textPrimary)
            }
            if scienceSport {
                Button { showsSports = true } label: { SettingsAction("Eigene Sportarten", icon: "plus.circle") }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $showsSports) { SportTypesSheet() }
            }
            Toggle(isOn: $scienceSleep) {
                Label("Genug Schlafzeit", systemImage: "moon.zzz")
                    .foregroundStyle(DS.Colors.textPrimary)
            }
            Toggle(isOn: $scienceLearning) {
                Label("Pausen beim Lernen", systemImage: "book")
                    .foregroundStyle(DS.Colors.textPrimary)
            }
            Toggle(isOn: $scienceGeneral) {
                Label("Volle Tage und Abende", systemImage: "calendar.badge.exclamationmark")
                    .foregroundStyle(DS.Colors.textPrimary)
            }
        } header: {
            DonnaSectionHeader("Hinweise von DONNA")
        } footer: {
            Text("DONNA schaut auf deinen Plan und meldet sich höchstens mit einem Hinweis auf einmal. Lehnst du eine Art dreimal ab, fragt sie, ob sie damit aufhören soll.")
                .foregroundStyle(DS.Colors.textTertiary)
        }
        .tint(DS.Colors.warmAccent)
        .toggleStyle(.switch)
    }

    private var resetSection: some View {
        Section {
            Button { showResetConfirmation = true } label: {
                SettingsAction("Beobachtetes löschen", icon: "trash", color: DS.Colors.destructive)
            }
            .buttonStyle(.plain)
        } footer: {
            Text("Löscht nur, was DONNA selbst beobachtet hat. Deine eigenen Angaben bleiben.")
                .foregroundStyle(DS.Colors.textTertiary)
        }
    }

    // MARK: - Actions

    private func deletePreferences(at offsets: IndexSet) {
        let handler = CommandHandler(modelContext: modelContext)
        for index in offsets {
            _ = handler.execute(.deleteLearnedItem(key: displayedPreferences[index].key))
        }
    }

    private func deleteObservedPreferences() {
        let handler = CommandHandler(modelContext: modelContext)
        for pref in preferences where pref.source == .observed || pref.key.hasPrefix("cooldown_") {
            _ = handler.execute(.deleteLearnedItem(key: pref.key))
        }
    }
}

// MARK: - PreferenceRow

private struct PreferenceRow: View {
    let preference: Preference

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                Text(preference.key.readableTitle)
                    .font(.body)
                Spacer()
                SourceBadge(source: preference.source)
            }
            Text(preference.value.readableValue)
                .font(.caption)
                .foregroundStyle(DS.Colors.textSecondary)
                .lineLimit(1)
            if let confirmedAt = preference.confirmedAt {
                Text("Bestätigt \(confirmedAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption2)
                    .foregroundStyle(DS.Colors.textTertiary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - SourceBadge

private struct SourceBadge: View {
    let source: PreferenceSource

    var body: some View {
        Text(source.localizedName)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(source.badgeColor.opacity(0.15))
            .foregroundStyle(source.badgeColor)
            .clipShape(Capsule())
    }
}

// MARK: - Extensions

private extension Trend {
    var localizedName: String {
        switch self {
        case .stable:    return "Stabil"
        case .improving: return "Wird besser"
        case .declining: return "Verschlechternd"
        }
    }

    var trendColor: Color {
        switch self {
        case .stable:    return DS.Colors.textSecondary
        case .improving: return DS.Colors.success
        case .declining: return DS.Colors.warmAccent
        }
    }
}

private extension PreferenceSource {
    var localizedName: String {
        switch self {
        case .explicit:  return "Von dir"
        case .observed:  return "Beobachtet"
        case .`default`: return "Standard"
        }
    }

    var badgeColor: Color {
        switch self {
        case .explicit:  return DS.Colors.warmAccent
        case .observed:  return DS.Colors.textSecondary
        case .`default`: return DS.Colors.textTertiary
        }
    }
}

private extension String {
    var readableTitle: String {
        switch self {
        case "productive_time_of_day": return "Produktive Tageszeit"
        case "productive_hours_start": return "Produktiv ab"
        case "productive_hours_end":   return "Produktiv bis"
        case let key where key.hasPrefix(Activities.separatePrefix):
            return "Bleibt ein eigener Termin: " + key.dropFirst(Activities.separatePrefix.count).capitalized
        case let key where key.hasPrefix(HintKind.mutedPrefix):
            return "Hinweise zu " + (HintKind(rawValue: String(key.dropFirst(HintKind.mutedPrefix.count)))?.topic ?? "")
        case let key where key.hasPrefix("exhaustion_day_"): return "Erholungstag " + key.dropFirst("exhaustion_day_".count)
        default: return replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var readableValue: String {
        switch self {
        case "morning":  return "Morgens"
        case "midday":   return "Mittags"
        case "evening":  return "Abends"
        case "variable": return "Wechselnd"
        case "aus":      return "Ausgeschaltet. Löschen schaltet sie wieder ein."
        case "true":     return "Ja"
        case "false":    return "Nein"
        case let hour where Int(hour).map((0...23).contains) == true: return hour + ":00 Uhr"
        default: return self
        }
    }
}

#Preview {
    NavigationStack {
        LearnedProfileView()
    }
    .modelContainer(for: [LearnedProfile.self, Preference.self], inMemory: true)
}
