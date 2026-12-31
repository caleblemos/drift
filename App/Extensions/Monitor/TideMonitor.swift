import DeviceActivity
import Foundation
import UserNotifications

/// Woken by iOS at a deadline, even when Drift isn't running.
final class TideMonitor: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) { check() }
    override func intervalDidEnd(for activity: DeviceActivityName) { check() }

    private func check() {
        TideStore.woke = .now
        guard let state = TideStore.load() else { return }
        if TideStore.apply(state) {
            let content = UNMutableNotificationContent()
            content.title = "The tide’s in"
            content.body = "Your apps are locked. Say what you’ve been doing and they come back."
            content.sound = .default
            content.categoryIdentifier = "check-in"
            content.threadIdentifier = "check-in"
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "tide", content: content, trigger: nil))
        } else if !state.isIn(at: .now) {
            try? TideStore.book(state, daily: false)
        }
    }
}
