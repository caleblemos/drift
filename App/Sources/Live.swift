import ActivityKit
import DriftKit
import UIKit

/// Drift is in the Dynamic Island only while a check-in waits for an answer. The notification asks first, and this follows if
/// nothing was said. iOS brings it out on time, even with the app closed, but takes the booking only while the app is open.
/// After an answer from a notification there is none booked, so that next check-in is just a notification.
@MainActor enum Live {
    private static let head = 60.0

    static func show(_ model: AppModel) {
        guard !model.isDemo else { return }
        let rule = model.tide.state.rule
        guard model.ready, let due = rule.waiting(at: .now) ?? rule.upcoming(after: .now) else { return end(Activity<TideActivity>.activities) }
        show(TideActivity.ContentState(due: due, locks: model.tide.isOn ? due.addingTimeInterval(Double(rule.grace) * 60) : nil))
    }

    private static func show(_ state: TideActivity.ContentState) {
        let shown = Activity<TideActivity>.activities
        let fits = shown.first { $0.content.state == state && [.pending, .active, .stale].contains($0.activityState) }
        end(shown.filter { $0.id != fits?.id })
        guard fits == nil, ActivityAuthorizationInfo().areActivitiesEnabled, UIApplication.shared.applicationState != .background else { return }
        // Stale once the apps are locked, which changes the words without the app running.
        let content = ActivityContent(state: state, staleDate: state.locks.map { max($0, .now.addingTimeInterval(1)) })
        let start = state.due.addingTimeInterval(head)
        if start > .now {
            // The notification already makes the sound.
            let alert = AlertConfiguration(title: "What did you do?", body: "Say it in a sentence", sound: .named("Silence.caf"))
            _ = try? Activity.request(attributes: TideActivity(), content: content, style: .standard, alertConfiguration: alert, start: start)
        } else {
            _ = try? Activity.request(attributes: TideActivity(), content: content)
        }
    }

    #if DEBUG
    /// DRIFT_SCREEN=live books one 12 seconds away, and live-locked shows one that was missed.
    static func pretend(locked: Bool) {
        end(Activity<TideActivity>.activities)
        let due = Date.now.addingTimeInterval(locked ? -400 : 12 - head)
        show(TideActivity.ContentState(due: due, locks: due.addingTimeInterval(300)))
    }
    #endif

    private static func end(_ activities: [Activity<TideActivity>]) {
        for activity in activities { Task { await activity.end(nil, dismissalPolicy: .immediate) } }
    }
}
