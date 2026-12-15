import SwiftUI
import SwiftData

/// V2-S7: after 22:00 and during the sleep hours the whole interface gets a little darker and warmer.
struct NightDimming: View {
    static let key = "donna_dims_at_night"
    @AppStorage(NightDimming.key) private var isOn = true
    @Query private var windows: [SleepWindow]

    var body: some View {
        if isOn {
            TimelineView(.everyMinute) { context in
                Color(hex: "#140A02")
                    .opacity(Self.isNight(context.date, window: windows.max { $0.date < $1.date }) ? 0.28 : 0)
                    .animation(.easeInOut(duration: 2), value: context.date)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    static func isNight(_ date: Date, window: SleepWindow?) -> Bool {
        let hour = Calendar.current.component(.hour, from: date)
        if hour >= 22 || hour < 5 { return true }
        return window.map { ConflictDetector().intersectsDailySleepWindow(start: date, end: date.addingTimeInterval(1), window: $0) } ?? false
    }
}
