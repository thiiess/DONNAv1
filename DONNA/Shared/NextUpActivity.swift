#if os(iOS)
import ActivityKit
import Foundation

/// The countdown in the Dynamic Island and on the lock screen (V2-S9).
struct NextUpAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var start: Date
        var end: Date
    }
    var entryID: UUID
    var accentHex: String
}
#endif
