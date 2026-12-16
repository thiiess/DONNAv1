import SwiftUI

/// An entry from another calendar. It can be looked at, not edited.
struct ExternalEventSheet: View {
    let event: CalendarEvent
    @Environment(\.dismiss) private var dismiss

    private var style: Date.FormatStyle { Date.FormatStyle(locale: Locale(identifier: "de_DE")) }

    private var when: String {
        let day = style.weekday(.wide).day().month(.wide)
        if event.isMultiDay { return "\(event.startTime.formatted(day)) bis \(event.endTime.formatted(day))" }
        if event.spansWholeDay { return "\(event.startTime.formatted(day)), ganztägig" }
        let cal = Calendar.current
        func clock(_ date: Date) -> String { String(format: "%02d:%02d", cal.component(.hour, from: date), cal.component(.minute, from: date)) }
        return "\(event.startTime.formatted(day)), \(clock(event.startTime))–\(clock(event.endTime)) Uhr"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.section) {
            VStack(alignment: .leading, spacing: 8) {
                Text(event.title).font(DS.Typography.heading).foregroundStyle(DS.Colors.textPrimary)
                Text(when).foregroundStyle(DS.Colors.textSecondary)
                if let place = event.location, !place.isEmpty {
                    Label(place, systemImage: "mappin.and.ellipse").font(.callout).foregroundStyle(DS.Colors.textSecondary)
                    MapButtons(place: place)
                }
            }
            Text("Aus deinem Kalender „\(ExternalCalendars.shared.calendarNames[event.id] ?? "")“. DONNA liest ihn nur, ändern kannst du den Termin dort.")
                .font(.callout)
                .foregroundStyle(DS.Colors.textTertiary)
            Spacer(minLength: 0)
            Button("Schließen") { dismiss() }
                .buttonStyle(.donna(.secondary, fillsWidth: true))
                .keyboardShortcut(.cancelAction)
        }
        .padding(DS.Spacing.section)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Colors.backgroundPrimary)
        #if os(macOS)
        .frame(width: 420, height: 330)
        #else
        .presentationDetents([.height(380)])
        #endif
    }
}

/// Opens the right sheet for an event, whoever it belongs to.
struct AnyEventSheet: View {
    let event: CalendarEvent
    var body: some View {
        if event.isExternal { ExternalEventSheet(event: event) } else { EventEditorSheet(event: event) }
    }
}

/// Settings: read other calendars, and which.
struct ExternalCalendarsSection: View {
    @Environment(\.openURL) private var openURL
    @AppStorage(ExternalCalendars.enabledKey) private var isEnabled = false
    private var calendars: ExternalCalendars { .shared }

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { isEnabled }, set: { on in
                if on { Swift.Task { _ = await calendars.enable() } } else { calendars.disable() }
            })) {
                Label("Andere Kalender einlesen", systemImage: "calendar.badge.plus")
            }
            if calendars.isDenied {
                VStack(alignment: .leading, spacing: 8) {
                    Text("DONNA darf deine Kalender gerade nicht lesen.").font(.callout).foregroundStyle(DS.Colors.textSecondary)
                    Button("In den Systemeinstellungen erlauben") { openURL(Self.settingsURL) }.buttonStyle(.donna)
                }
            } else if isEnabled {
                ForEach(calendars.sources) { source in
                    Toggle(isOn: Binding(get: { calendars.isShown(source) }, set: { calendars.setShown(source, $0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.title)
                            Text(source.account).font(.caption).foregroundStyle(DS.Colors.textTertiary)
                        }
                    }
                }
            }
        } header: {
            DonnaSectionHeader("Andere Kalender")
        } footer: {
            Text("Zum Beispiel Apple, Google oder Outlook, wenn sie auf diesem Gerät eingerichtet sind. DONNA plant darum herum, ändert dort nichts und gibt die Termine nicht an Gemini weiter.")
                .foregroundStyle(DS.Colors.textTertiary)
        }
        .listRowBackground(DS.Colors.backgroundSecondary)
    }

    private static var settingsURL: URL {
        #if os(iOS)
        URL(string: UIApplication.openSettingsURLString)!
        #else
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!
        #endif
    }
}
