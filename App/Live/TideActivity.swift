import ActivityKit
import Foundation

/// The tide on the Lock Screen and in the Dynamic Island.
struct TideActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var from: Date
        var next: Date
        /// When the apps lock if nothing is said, or nil with the lock off.
        var locks: Date?
        /// Minutes of real work today.
        var work: Double
    }

    var started: Date
}
