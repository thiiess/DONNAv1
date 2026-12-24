import Foundation
import SwiftData

/// Roughly when a routine with a changing time fits.
enum DayPart: String, Codable, CaseIterable {
    case morning, midday, evening
    var label: String {
        switch self {
        case .morning: "morgens"
        case .midday: "mittags"
        case .evening: "abends"
        }
    }
}

@Model class Routine {
    @Attribute(.unique) var id: UUID
    var title: String
    var frequency: RoutineFrequency
    var preferredTimeOfDay: Date?
    var durationMinutes: Int
    var priority: Priority
    var isActive: Bool
    var category: RoutineCategory
    var colorHex: String
    var maxSkipsBeforeWarning: Int
    var createdAt: Date
    /// Chosen weekdays for `.custom`, one bit per Calendar weekday (1 = Sunday … 7 = Saturday).
    var weekdayMask: Int = 0
    /// No fixed time: DONNA asks the day before (FlexibleTime).
    var isFlexible: Bool = false
    var dayPartRaw: String?
    /// „Jeden 2. Tag" (2 or more), counted from `intervalStart`; only with `.custom`.
    /// `intervalStart` also holds back any other rhythm until that day.
    var intervalDays: Int = 0
    var intervalStart: Date?
    var kindRaw: String?
    /// Further times on the same day, „13:00,20:00"; the first one is `preferredTimeOfDay`.
    var extraTimesRaw: String?
    @Relationship(deleteRule: .cascade, inverse: \RoutineOccurrence.routine) var occurrences: [RoutineOccurrence] = []

    init(id: UUID = UUID(), title: String, frequency: RoutineFrequency, preferredTimeOfDay: Date? = nil, durationMinutes: Int, priority: Priority = .none, isActive: Bool = true, category: RoutineCategory = .custom, colorHex: String = "#FFFFFF", maxSkipsBeforeWarning: Int = 2, createdAt: Date = Date(), weekdays: [Int] = []) {
        self.id = id
        self.title = title
        self.frequency = frequency
        self.preferredTimeOfDay = preferredTimeOfDay
        self.durationMinutes = durationMinutes
        self.priority = priority
        self.isActive = isActive
        self.category = category
        self.colorHex = colorHex
        self.maxSkipsBeforeWarning = maxSkipsBeforeWarning
        self.createdAt = createdAt
        self.weekdayMask = Routine.mask(weekdays)
    }

    /// Deleted, or gone with the context: views must not read its fields any more.
    var isGone: Bool { isDeleted || modelContext == nil }

    var kind: RoutineKind { kindRaw.flatMap(RoutineKind.init(rawValue:)) ?? .build }
    /// Minutes since midnight.
    var extraTimes: [Int] {
        get { (extraTimesRaw ?? "").split(separator: ",").compactMap { part in
            let p = part.split(separator: ":").compactMap { Int($0) }
            return p.count == 2 ? p[0] * 60 + p[1] : nil
        } }
        set { extraTimesRaw = newValue.isEmpty ? nil : newValue.sorted().map { String(format: "%02d:%02d", $0 / 60, $0 % 60) }.joined(separator: ",") }
    }

    var dayPart: DayPart? { dayPartRaw.flatMap(DayPart.init(rawValue:)) }

    /// „18:00", „Uhrzeit am Vortag, abends" or nothing.
    var timeLabel: String? {
        if isFlexible { return "Uhrzeit am Vortag" + (dayPart.map { ", \($0.label)" } ?? "") }
        return preferredTimeOfDay.map { time in
            let c = Calendar.current.dateComponents([.hour, .minute], from: time)
            let first = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
            return ([first] + (extraTimesRaw ?? "").split(separator: ",").map(String.init)).sorted().joined(separator: ", ")
        }
    }

    static func mask(_ weekdays: [Int]) -> Int { weekdays.reduce(0) { $0 | (1 << $1) } }

    var weekdays: [Int] { (1...7).filter { weekdayMask & (1 << $0) != 0 } }

    /// Monday first, whatever the device's region says.
    static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]
    static let weekdayShort = [1: "So", 2: "Mo", 3: "Di", 4: "Mi", 5: "Do", 6: "Fr", 7: "Sa"]

    var frequencyLabel: String {
        if kind == .due { return "Alle \(max(2, intervalDays)) Tage ab dem letzten Mal" }
        switch frequency {
        case .daily:    return "Täglich"
        case .weekdays: return "Mo–Fr"
        case .weekly:
            return "Jeden " + (Self.weekdayShort[Calendar.current.component(.weekday, from: createdAt)] ?? "")
        case .custom where intervalDays > 1:
            return "Jeden \(intervalDays). Tag"
        case .custom:
            let days = Self.weekdayOrder.filter { weekdays.contains($0) }.compactMap { Self.weekdayShort[$0] }
            if days.count == 7 { return "Täglich" }
            return days.isEmpty ? "Keine festen Tage" : days.joined(separator: ", ")
        }
    }
}

extension RoutineCategory {
    var label: String {
        switch self {
        case .sleep: return "Schlaf"
        case .sport: return "Sport"
        case .learning: return "Lernen"
        case .skincare: return "Pflege"
        case .nutrition: return "Ernährung"
        case .custom: return "Sonstiges"
        }
    }

    var icon: String {
        switch self {
        case .sleep: return "moon.fill"
        case .sport: return "figure.run"
        case .learning: return "book.fill"
        case .skincare: return "sparkles"
        case .nutrition: return "fork.knife"
        case .custom: return "star.fill"
        }
    }
}
