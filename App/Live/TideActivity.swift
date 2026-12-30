import ActivityKit
import Foundation

/// A check-in that is waiting for an answer, on the Lock Screen and in the Dynamic Island.
struct TideActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var due: Date
        /// When the apps lock if nothing is said, or nil with the lock off.
        var locks: Date?
    }
}
