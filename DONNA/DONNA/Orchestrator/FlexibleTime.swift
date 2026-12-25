import Foundation
import SwiftData

/// Routines whose time changes („mal morgens, mal abends"): DONNA asks the day before
/// (OpenQuestionCard and a notification) and offers times that fit between the entries of that day.
@MainActor
enum FlexibleTime {

    /// Up to three free starts on the day of `occurrence` (or on `other`, for moving it there), in order.
    /// `everyHalfHour`: every free half hour of the day instead of up to three near the usual times.
    static func slots(for occurrence: RoutineOccurrence, on other: Date? = nil, everyHalfHour: Bool = false, modelContext: ModelContext, now: Date = Date()) -> [Date] {
        guard let routine = occurrence.routine else { return [] }
        let cal = Calendar.current
        let day = cal.startOfDay(for: other ?? occurrence.scheduledDate)
        let length = TimeInterval(occurrence.minutes * 60)
        let events = (((try? modelContext.fetch(FetchDescriptor<CalendarEvent>())) ?? []) + ExternalCalendars.shared.events)
        let others = ((try? modelContext.fetch(FetchDescriptor<RoutineOccurrence>())) ?? []).filter {
            $0.id != occurrence.id && $0.status == .scheduled && $0.routine != nil && NotificationPlanner.hasTime($0) && cal.isDate($0.scheduledDate, inSameDayAs: day)
        }
        let sleep = (try? modelContext.fetch(FetchDescriptor<SleepWindow>())) ?? []
        let detector = ConflictDetector()
        let buffer: TimeInterval = 15 * 60

        func isFree(_ start: Date) -> Bool {
            let end = start.addingTimeInterval(length)
            guard start > now.addingTimeInterval(buffer), cal.isDate(end, inSameDayAs: day) else { return false }
            return !detector.checkTimedEvent(start: start, end: end, against: [], sleepWindows: sleep).hasConflicts
                && !detector.checkTimedEvent(start: start.addingTimeInterval(-buffer), end: end.addingTimeInterval(buffer), against: events, sleepWindows: []).hasConflicts
                && !others.contains { $0.scheduledDate < end.addingTimeInterval(buffer)
                    && start.addingTimeInterval(-buffer) < $0.scheduledDate.addingTimeInterval(TimeInterval(($0.minutes) * 60)) }
        }
        func at(_ minutes: Int) -> Date? { cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) }

        // Half an hour after getting up at the earliest, on the half hour.
        let wake = sleep.filter(\.isProtected).max { $0.date < $1.date }.map { cal.component(.hour, from: $0.wakeTime) * 60 + cal.component(.minute, from: $0.wakeTime) } ?? 7 * 60
        let early = wake < 12 * 60 ? (wake + 30 + 29) / 30 * 30 : 9 * 60
        let anchors: [Int] = switch routine.dayPart {
        case .morning: [early, early + 90, 10 * 60 + 30]
        case .midday:  [12 * 60, 13 * 60 + 30, 15 * 60]
        case .evening: [18 * 60, 19 * 60 + 30, 17 * 60]
        case nil:      [early, 18 * 60, 13 * 60]
        }
        if everyHalfHour {
            return stride(from: early, through: 23 * 60, by: 30).compactMap { at($0) }.filter(isFree)
        }
        // What worked before comes first.
        let done = routine.occurrences.filter { $0.status == .completed && NotificationPlanner.hasTime($0) }
            .map { cal.component(.hour, from: $0.scheduledDate) * 60 }
        let usual = Dictionary(grouping: done, by: { $0 }).filter { $0.value.count >= 2 }.max { $0.value.count < $1.value.count }?.key

        var result: [Date] = []
        for anchor in ([usual].compactMap { $0 } + anchors) {
            // The nearest free half hour around each wish.
            for shift in [0, 30, -30, 60, -60, 90, 120] {
                guard (0..<24 * 60).contains(anchor + shift), let start = at(anchor + shift), isFree(start),
                      !result.contains(where: { abs($0.timeIntervalSince(start)) < 3600 }) else { continue }
                result.append(start)
                break
            }
        }
        return result.prefix(3).sorted()
    }

    static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
