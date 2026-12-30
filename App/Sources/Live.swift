import ActivityKit
import DriftKit
import UIKit

/// Keeps the Live Activity on the next check-in. iOS lets it start only while the app is open and ends it after eight hours,
/// so opening the app renews one that is getting old.
@MainActor enum Live {
    static func show(_ model: AppModel) {
        let running = Activity<TideActivity>.activities
        let rule = model.tide.state.rule
        guard model.ready, !model.isDemo, ActivityAuthorizationInfo().areActivitiesEnabled,
              let due = rule.deadline(after: .now)?.addingTimeInterval(-Double(rule.grace) * 60),
              due.timeIntervalSinceNow < 2 * 3600 else { return end(running) }
        let state = TideActivity.ContentState(from: due.addingTimeInterval(-Double(rule.profile.interval) * 60), next: due,
                                              locks: model.tide.isOn ? due.addingTimeInterval(Double(rule.grace) * 60) : nil,
                                              work: model.report([Day(containing: .now)]).total(.work))
        // Stale at the check-in, so iOS can show it as late with the app closed. It may not bother, so the words fit either way.
        let content = ActivityContent(state: state, staleDate: max(due, .now.addingTimeInterval(1)))
        let open = UIApplication.shared.applicationState == .active
        if let current = running.first(where: { $0.activityState == .active || $0.activityState == .stale }),
           !open || current.attributes.started.timeIntervalSinceNow > -4 * 3600 {
            Task { await current.update(content) }
        } else if open {
            end(running)
            _ = try? Activity.request(attributes: TideActivity(started: .now), content: content)
        }
    }

    #if DEBUG
    /// DRIFT_SCREEN=live shows one mid-way, and live-due one that runs out after 40 seconds.
    static func pretend(due: Bool) {
        end(Activity<TideActivity>.activities)
        let next = Date.now.addingTimeInterval(due ? 40 : 754)
        let state = TideActivity.ContentState(from: next.addingTimeInterval(-1200), next: next, locks: next.addingTimeInterval(300), work: 219)
        _ = try? Activity.request(attributes: TideActivity(started: .now), content: ActivityContent(state: state, staleDate: next))
    }
    #endif

    private static func end(_ activities: [Activity<TideActivity>]) {
        for activity in activities { Task { await activity.end(nil, dismissalPolicy: .immediate) } }
    }
}
