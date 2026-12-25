import SwiftUI
import SwiftData

// MARK: - Private supporting types

private enum ProductiveTime: String, CaseIterable, Identifiable {
    case morning, midday, evening, variable
    var id: String { rawValue }

    var title: String {
        switch self {
        case .morning:  return "Morgen"
        case .midday:   return "Mittag"
        case .evening:  return "Abend"
        case .variable: return "Variabel"
        }
    }

    var icon: String {
        switch self {
        case .morning:  return "sunrise.fill"
        case .midday:   return "sun.max.fill"
        case .evening:  return "moon.fill"
        case .variable: return "arrow.left.arrow.right"
        }
    }

    var preferredStart: Int {
        switch self {
        case .morning:  return 7
        case .midday:   return 12
        case .evening:  return 18
        case .variable: return 9
        }
    }

    var preferredEnd: Int {
        switch self {
        case .morning:  return 12
        case .midday:   return 17
        case .evening:  return 22
        case .variable: return 17
        }
    }
}

private enum RoutineChoice: String, CaseIterable, Identifiable {
    case sport, learning, skincare, nutrition
    var id: String { rawValue }

    var title: String {
        switch self {
        case .sport:     return "Sport"
        case .learning:  return "Lernen"
        case .skincare:  return "Pflege"
        case .nutrition: return "Ernährung"
        }
    }

    var icon: String {
        switch self {
        case .sport:     return "figure.run"
        case .learning:  return "book.fill"
        case .skincare:  return "sparkles"
        case .nutrition: return "fork.knife"
        }
    }

    var category: RoutineCategory {
        switch self {
        case .sport:     return .sport
        case .learning:  return .learning
        case .skincare:  return .skincare
        case .nutrition: return .nutrition
        }
    }

}

// MARK: - OnboardingView

struct OnboardingView: View {
    @Environment(\.modelContext) private var modelContext
    @AppStorage("donna_onboarding_completed") private var completed = false

    @State private var step = 0
    @State private var bedtime = Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var wakeTime = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var productiveTime: ProductiveTime = .morning
    @State private var selectedRoutines: Set<RoutineChoice> = []

    private let totalSteps = 5

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Progress dots at top
                progressDots
                    .padding(.horizontal, DS.Spacing.horizontal)
                    .padding(.top, DS.Spacing.vertical)
                    .padding(.bottom, DS.Spacing.section)

                ScrollView {
                    stepContent
                        .padding(.horizontal, DS.Spacing.horizontal)
                        .padding(.bottom, 40)
                }
                .scrollIndicators(.hidden)

                navigationRow
                    .padding(.horizontal, DS.Spacing.horizontal)
                    .padding(.vertical, DS.Spacing.vertical)
                    .background(DS.Colors.backgroundPrimary)
            }
            .background(DS.Colors.backgroundPrimary)
        }
        .interactiveDismissDisabled()
    }

    // MARK: - Progress dots

    private var progressDots: some View {
        HStack(spacing: 6) {
            ForEach(0..<totalSteps, id: \.self) { i in
                Circle()
                    .fill(i == step ? DS.Colors.accent : (i < step ? DS.Colors.accent.opacity(0.4) : DS.Colors.separator))
                    .frame(width: i == step ? 8 : 6, height: i == step ? 8 : 6)
                    .animation(DS.animation, value: step)
            }
        }
    }

    // MARK: - Step content

    @ViewBuilder
    private var stepContent: some View {
        Group {
            switch step {
            case 0: SleepStep(bedtime: $bedtime, wakeTime: $wakeTime)
            case 1: ProductiveTimeStep(selected: $productiveTime)
            case 2: RoutinesStep(selected: $selectedRoutines)
            case 3: CalendarStep()
            default: PrivacyStep()
            }
        }
        .id(step)
        .transition(.asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal:   .move(edge: .leading).combined(with: .opacity)
        ))
    }

    // MARK: - Navigation row

    private var navigationRow: some View {
        HStack {
            if step > 0 {
                Button("Zurück") { withAnimation(DS.animation) { step -= 1 } }
                    .buttonStyle(.donna(.secondary))
            }

            Spacer()

            if step < totalSteps - 1 {
                Button("Weiter") { withAnimation(DS.animation) { step += 1 } }
                    .buttonStyle(.donna)
            } else {
                Button("Loslegen", action: finish).buttonStyle(.donna)
            }
        }
    }

    // MARK: - Completion

    private func finish() {
        let handler = CommandHandler(modelContext: modelContext)

        // Sleep window
        _ = handler.execute(.setSleepWindow(bedtime: bedtime, wakeTime: wakeTime))

        // Explicit preferences from onboarding choices
        let preferences: [(key: String, value: String)] = [
            ("productive_time_of_day", productiveTime.rawValue),
            ("productive_hours_start", "\(productiveTime.preferredStart)"),
            ("productive_hours_end",   "\(productiveTime.preferredEnd)"),
        ]
        for pref in preferences {
            _ = handler.execute(.setExplicitPreference(key: pref.key, value: pref.value))
        }

        // How often and when is settled in the chat, not guessed here.
        if !selectedRoutines.isEmpty {
            let chosen = RoutineChoice.allCases.filter(selectedRoutines.contains)
            RoutineSetup.defaults.set(chosen.map(\.category.rawValue), forKey: RoutineSetup.wishesKey)
            let names = chosen.map(\.title)
            let list = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " und " + (names.last ?? "")
            _ = handler.execute(.postAssistantMessage(
                content: "Du möchtest dir regelmäßig Zeit nehmen für \(list). Sollen wir kurz klären, wie oft und wann?",
                outputType: .interpretation, isLocalOnly: true,
                actionsJSON: HintPayload(kind: .timing, actions: [
                    HintAction(label: "Ja, gern", effect: .say, value: RoutineSetup.startLabel),
                    HintAction(label: "Später", effect: .close),
                ]).json))
        }

        completed = true
    }
}

// MARK: - Step 1: Sleep

private struct SleepStep: View {
    @Binding var bedtime: Date
    @Binding var wakeTime: Date

    var body: some View {
        VStack(spacing: DS.Spacing.section) {
            StepHeader(
                icon: "moon.stars.fill",
                title: "Schlafzeit",
                subtitle: "In dieser Zeit legt DONNA keine Termine an"
            )

            VStack(spacing: 0) {
                timeRow(label: "Schlafen ab", icon: "bed.double.fill", selection: $bedtime)
                Rectangle()
                    .fill(DS.Colors.separator)
                    .frame(height: 1)
                    .padding(.leading, 60)
                timeRow(label: "Aufstehen um", icon: "alarm.fill", selection: $wakeTime)
            }
            .dsCard()
        }
    }

    @ViewBuilder
    private func timeRow(label: String, icon: String, selection: Binding<Date>) -> some View {
        let name = HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(DS.Colors.textSecondary)
                .frame(minWidth: 28)
            Text(label)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Colors.textPrimary)
                // Never „Schla-fen ab" (R3-19): at the largest text the time goes below.
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        let picker = DatePicker("", selection: selection, displayedComponents: .hourAndMinute)
            .labelsHidden()
            .colorScheme(.dark)
        ViewThatFits(in: .horizontal) {
            HStack {
                name
                Spacer()
                picker
            }
            VStack(alignment: .leading, spacing: 8) {
                name
                picker
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DS.Spacing.horizontal)
        .padding(.vertical, DS.Spacing.vertical + 4)
    }
}

// MARK: - Step 2: Productive time

private struct ProductiveTimeStep: View {
    @Binding var selected: ProductiveTime

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        VStack(spacing: DS.Spacing.section) {
            StepHeader(
                icon: "sun.max.fill",
                title: "Produktive Zeit",
                subtitle: "Wann fällt dir Konzentriertes am leichtesten?\nDafür schlägt DONNA dann Zeiten vor."
            )

            LazyVGrid(columns: columns, spacing: DS.Spacing.vertical) {
                ForEach(ProductiveTime.allCases) { choice in
                    productiveCard(choice)
                }
            }
        }
    }

    @ViewBuilder
    private func productiveCard(_ choice: ProductiveTime) -> some View {
        let isOn = selected == choice
        Button { selected = choice } label: {
            VStack(spacing: DS.Spacing.vertical) {
                Image(systemName: choice.icon)
                    .font(.system(size: 32))
                    .foregroundStyle(isOn ? DS.Colors.accent : DS.Colors.textTertiary)
                Text(choice.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(isOn ? DS.Colors.textPrimary : DS.Colors.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 110)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.card)
                    .fill(isOn ? DS.Colors.accent.opacity(0.12) : DS.Colors.backgroundSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.Radius.card)
                            .stroke(isOn ? DS.Colors.accent : Color.clear, lineWidth: 1.5)
                    )
            )
        }
        .buttonStyle(.plain)
        .animation(DS.animation, value: isOn)
    }
}

// MARK: - Step 3: Routines

private struct RoutinesStep: View {
    @Binding var selected: Set<RoutineChoice>

    var body: some View {
        VStack(spacing: DS.Spacing.section) {
            StepHeader(
                icon: "arrow.clockwise",
                title: "Was soll regelmäßig vorkommen?",
                subtitle: "Wie oft und wann, klärst du gleich mit DONNA im Chat."
            )

            VStack(spacing: DS.Spacing.vertical) {
                ForEach(RoutineChoice.allCases) { choice in
                    routineRow(choice)
                }
            }
        }
    }

    @ViewBuilder
    private func routineRow(_ choice: RoutineChoice) -> some View {
        let isOn = selected.contains(choice)
        Button {
            withAnimation(DS.animation) {
                if isOn { selected.remove(choice) } else { selected.insert(choice) }
            }
        } label: {
            HStack(spacing: DS.Spacing.vertical) {
                Image(systemName: choice.icon)
                    .font(.title3)
                    .foregroundStyle(DS.Colors.category(choice.category))
                    .frame(width: 28)

                Text(choice.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(DS.Colors.textPrimary)

                Spacer()

                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? DS.Colors.accent : DS.Colors.textTertiary)
            }
            .padding(.horizontal, DS.Spacing.horizontal)
            .padding(.vertical, DS.Spacing.vertical)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.card)
                    .fill(isOn ? DS.Colors.accent.opacity(0.08) : DS.Colors.backgroundSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.Radius.card)
                            .stroke(isOn ? DS.Colors.accent.opacity(0.4) : Color.clear, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Step 4: Other calendars

private struct CalendarStep: View {
    @AppStorage(ExternalCalendars.enabledKey) private var isEnabled = false

    var body: some View {
        VStack(spacing: DS.Spacing.section) {
            StepHeader(
                icon: "calendar.badge.plus",
                title: "Deine Kalender",
                subtitle: "DONNA kann lesen, was du schon geplant hast,\nund plant darum herum. Dort ändert sie nichts."
            )
            if isEnabled {
                Label("Wird eingelesen", systemImage: "checkmark.circle.fill")
                    .font(.body.weight(.medium))
                    .foregroundStyle(DS.Colors.success)
            } else if ExternalCalendars.shared.isDenied {
                Text("Das ist gerade nicht erlaubt. Du kannst es später in den Einstellungen nachholen.")
                    .font(.callout)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .multilineTextAlignment(.center)
            } else {
                Button("Kalender einlesen") { Swift.Task { _ = await ExternalCalendars.shared.enable() } }
                    .buttonStyle(.donna)
                Text("Oder einfach weiter. In den Einstellungen geht das jederzeit.")
                    .font(.caption)
                    .foregroundStyle(DS.Colors.textTertiary)
            }
        }
    }
}

// MARK: - Step 5: Privacy

private struct PrivacyStep: View {
    var body: some View {
        VStack(spacing: DS.Spacing.section) {
            StepHeader(
                icon: "lock.shield.fill",
                title: "Datenschutz",
                subtitle: "Was passiert mit deinen Daten?"
            )

            VStack(spacing: 0) {
                privacyRow(
                    icon: "iphone",
                    title: "Bleibt auf deinem Gerät",
                    detail: "Kalender, Aufgaben, Routinen, Schlafzeit, Briefings und Notizen."
                )
                Rectangle()
                    .fill(DS.Colors.separator)
                    .frame(height: 1)
                    .padding(.leading, 60)
                privacyRow(
                    icon: "arrow.triangle.2.circlepath",
                    title: "Geht an Gemini",
                    detail: "Was du im Chat schreibst, DONNAs Vorschläge, die Zeiten deiner nächsten 12 Stunden ohne Titel, deine Schlafzeiten und die Arten deiner Routinen."
                )
                Rectangle()
                    .fill(DS.Colors.separator)
                    .frame(height: 1)
                    .padding(.leading, 60)
                privacyRow(
                    icon: "key.fill",
                    title: "API-Schlüssel",
                    detail: "Liegt nur im Schlüsselbund dieses Geräts. Du trägst ihn in den Einstellungen ein."
                )
            }
            .dsCard()

            Link(destination: URL(string: "https://aistudio.google.com")!) {
                HStack {
                    Image(systemName: "key.badge.plus")
                    Text("Kostenlosen API-Schlüssel holen")
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.caption)
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(DS.Colors.accent)
                .padding(.horizontal, DS.Spacing.horizontal)
                .padding(.vertical, DS.Spacing.vertical)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.card)
                        .fill(DS.Colors.accent.opacity(0.1))
                        .overlay(
                            RoundedRectangle(cornerRadius: DS.Radius.card)
                                .stroke(DS.Colors.accent.opacity(0.3), lineWidth: 1)
                        )
                )
            }
        }
    }

    @ViewBuilder
    private func privacyRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: DS.Spacing.vertical) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(DS.Colors.textSecondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DS.Colors.textPrimary)
                Text(detail)
                    .font(DS.Typography.caption)
                    .foregroundStyle(DS.Colors.textSecondary)
            }
        }
        .padding(.horizontal, DS.Spacing.horizontal)
        .padding(.vertical, DS.Spacing.vertical)
    }
}

// MARK: - Shared step header

private struct StepHeader: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: DS.Spacing.vertical) {
            Image(systemName: icon)
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(DS.Colors.accent)
            Text(title)
                .font(DS.Typography.heading)
                .foregroundStyle(DS.Colors.textPrimary)
                .multilineTextAlignment(.center)
            Text(subtitle)
                .font(DS.Typography.caption)
                .foregroundStyle(DS.Colors.textSecondary)
                .multilineTextAlignment(.center)
        }
    }
}
