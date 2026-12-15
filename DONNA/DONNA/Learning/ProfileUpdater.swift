import Foundation
import SwiftData

/// Consumes a PatternResult and updates LearnedProfile (shown in Settings).
/// It deliberately asks nothing in the chat: the former „Soll ich das festhalten?" questions
/// stored nothing on a yes and judged the user by percentages (removed 15.12.2026).
@MainActor
final class ProfileUpdater {

    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Public API

    func update(with result: PatternResult) {
        syncLearnedProfile(result)
    }

    // MARK: - LearnedProfile sync

    private func syncLearnedProfile(_ result: PatternResult) {
        let profile = fetchOrCreateProfile()

        if let sleep = result.sleep {
            profile.avgBedtime = dateFromHour(sleep.avgBedtimeHour)
            profile.avgSleepDuration = sleep.avgDurationHours
            profile.sleepTrend = sleep.trend
        }

        // Encode routine adherence map  [routineId: rate]
        let adherenceMap = Dictionary(
            uniqueKeysWithValues: result.routineAdherence.map {
                ($0.routineId.uuidString, $0.adherenceRate)
            }
        )
        profile.routineAdherence = (try? JSONEncoder().encode(adherenceMap)) ?? Data()

        // Encode weekly productivity map  ["1": rate, ...]
        let weeklyMap = Dictionary(
            uniqueKeysWithValues: result.weeklyProductivity.map { (String($0.key), $0.value) }
        )
        profile.weeklyPatterns = (try? JSONEncoder().encode(weeklyMap)) ?? Data()

        let focus = FocusTime.learned(modelContext: context)
        profile.productiveHoursStart = focus
        profile.productiveHoursEnd = focus.map { $0 + 3 }
        profile.lastUpdated = Date()
        profile.totalDataPoints = result.totalDataPoints

        try? context.save()
    }

    // MARK: - Confirmation (called by CommandHandler.handleConfirmPreference)

    func confirmPreference(key: String, value: String) {
        if let existing = fetchPreference(key: key) {
            existing.value = value
            existing.confirmedAt = Date()
            existing.isActive = true
            existing.source = .observed
        } else {
            context.insert(Preference(
                key: key,
                value: value,
                scope: .global,
                isActive: true,
                source: .observed,
                confirmedAt: Date()
            ))
        }
        try? context.save()
    }

    // MARK: - Helpers

    private func fetchOrCreateProfile() -> LearnedProfile {
        let descriptor = FetchDescriptor<LearnedProfile>()
        if let existing = try? context.fetch(descriptor).first {
            return existing
        }
        let profile = LearnedProfile()
        context.insert(profile)
        return profile
    }

    private func fetchPreference(key: String) -> Preference? {
        let descriptor = FetchDescriptor<Preference>()
        return (try? context.fetch(descriptor))?.first { $0.key == key }
    }

    private func dateFromHour(_ hour: Double) -> Date {
        var comps = DateComponents()
        comps.hour = Int(hour) % 24
        comps.minute = Int((hour - Double(Int(hour))) * 60)
        comps.second = 0
        return Calendar.current.date(from: comps) ?? Date()
    }
}
