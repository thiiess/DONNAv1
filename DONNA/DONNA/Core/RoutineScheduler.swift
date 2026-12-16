import Foundation

final class RoutineScheduler {

    /// Generates `RoutineOccurrence` objects for every applicable day in [start, end].
    ///
    /// The caller is responsible for inserting the returned objects into the
    /// ModelContext and for avoiding duplicates (pass `skipping:` if needed).
    ///
    /// - Parameter skipping: Set of `startOfDay` dates that already have an
    ///   occurrence, so they are not generated again.
    func generateOccurrences(
        for routine: Routine,
        from start: Date,
        to end: Date,
        skipping existingDates: Set<Date> = []
    ) -> [RoutineOccurrence] {
        // „Wenn fällig" has one open entry at a time (CommandHandler.settleDue).
        guard routine.isActive, routine.kind != .due, start <= end else { return [] }

        let calendar = Calendar.current
        // For .weekly: anchor to the weekday the routine was created on.
        let referenceWeekday = calendar.component(.weekday, from: routine.createdAt)

        var occurrences: [RoutineOccurrence] = []
        var cursor = calendar.startOfDay(for: start)
        let dayEnd = calendar.startOfDay(for: end)

        while cursor <= dayEnd {
            if !existingDates.contains(cursor),
               shouldOccur(on: cursor, routine: routine, referenceWeekday: referenceWeekday, calendar: calendar) {
                let scheduled = resolvedScheduledDate(on: cursor, routine: routine, calendar: calendar)
                occurrences.append(RoutineOccurrence(routine: routine, scheduledDate: scheduled))
                for extra in routine.preferredTimeOfDay == nil ? [] : routine.extraTimes {
                    guard let time = calendar.date(bySettingHour: extra / 60, minute: extra % 60, second: 0, of: cursor), time != scheduled else { continue }
                    occurrences.append(RoutineOccurrence(routine: routine, scheduledDate: time))
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }

        return occurrences
    }

    /// Returns `true` if the routine should fire on the given date.
    func occursOn(date: Date, routine: Routine) -> Bool {
        let calendar = Calendar.current
        let referenceWeekday = calendar.component(.weekday, from: routine.createdAt)
        return shouldOccur(
            on: calendar.startOfDay(for: date),
            routine: routine,
            referenceWeekday: referenceWeekday,
            calendar: calendar
        )
    }

    /// Every n-th day counts from today if today has an entry, otherwise from tomorrow.
    static func defaultStart(for routine: Routine, now: Date = Date()) -> Date {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let hasToday = routine.occurrences.contains { cal.isDate($0.scheduledDate, inSameDayAs: now) }
        return hasToday ? today : cal.date(byAdding: .day, value: 1, to: today) ?? today
    }

    // MARK: - Private

    private func shouldOccur(
        on day: Date,
        routine: Routine,
        referenceWeekday: Int,
        calendar: Calendar
    ) -> Bool {
        // „ab Donnerstag": nothing before that.
        if let start = routine.intervalStart, day < calendar.startOfDay(for: start) { return false }
        switch routine.frequency {
        case .daily:
            return true
        case .weekdays:
            // Calendar.weekday: 1 = Sunday, 2 = Monday … 6 = Friday, 7 = Saturday
            let weekday = calendar.component(.weekday, from: day)
            return (2...6).contains(weekday)
        case .weekly:
            return calendar.component(.weekday, from: day) == referenceWeekday
        case .custom where routine.intervalDays > 1:
            let start = calendar.startOfDay(for: routine.intervalStart ?? routine.createdAt)
            let days = calendar.dateComponents([.day], from: start, to: day).day ?? 0
            return days >= 0 && days % routine.intervalDays == 0
        case .custom:
            return routine.weekdays.contains(calendar.component(.weekday, from: day))
        }
    }

    /// Combines `day` (date-only) with the time from `routine.preferredTimeOfDay`.
    /// Falls back to midnight if no preferred time is set.
    private func resolvedScheduledDate(on day: Date, routine: Routine, calendar: Calendar) -> Date {
        guard let preferred = routine.preferredTimeOfDay else {
            return calendar.startOfDay(for: day)
        }
        let components = calendar.dateComponents([.hour, .minute], from: preferred)
        return calendar.date(
            bySettingHour: components.hour ?? 0,
            minute: components.minute ?? 0,
            second: 0,
            of: day
        ) ?? calendar.startOfDay(for: day)
    }
}
