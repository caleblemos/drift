import DriftKit
import UserNotifications

/// The check-ins: one repeating notification for each slot of the day, so they keep coming even if the app is never opened.
enum Nudges {
    static let category = "check-in"
    static let talk = "talk", same = "same", type = "type"

    static func register() {
        let actions: [UNNotificationAction] = [
            UNNotificationAction(identifier: talk, title: "Talk", options: .foreground, icon: .init(systemImageName: "mic")),
            UNNotificationAction(identifier: same, title: "Same as before", icon: .init(systemImageName: "arrow.uturn.left")),
            UNTextInputNotificationAction(identifier: type, title: "Type it", options: [], icon: .init(systemImageName: "keyboard"),
                                          textInputButtonTitle: "Log", textInputPlaceholder: "What did you do?")
        ]
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: actions, intentIdentifiers: [])
        ])
    }

    static func ask() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    private static let lines = ["What did you just do?", "Where did that go?", "Be honest. What was that?", "Say what you actually did."]

    /// `quietUntil` skips ahead: the slots after it are booked one by one until the app next opens.
    static func schedule(_ profile: Profile, quietUntil: Date?) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        let quiet = quietUntil.flatMap { $0 > .now ? $0 : nil }
        var upcoming = quiet
        for slot in profile.slots {
            let content = UNMutableNotificationContent()
            content.title = lines[slot / max(1, profile.interval) % lines.count]
            content.body = "The last \(profile.interval) minutes. Tap and talk, or hold for quick answers."
            content.categoryIdentifier = category
            content.threadIdentifier = category
            content.sound = .default
            var parts = DateComponents(hour: slot / 60 % 24, minute: slot % 60)
            if quiet != nil {
                guard let next = upcoming.flatMap({ profile.nextSlot(after: $0) }) else { break }
                parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: next)
                upcoming = next
            }
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: quiet == nil)
            try? await center.add(UNNotificationRequest(identifier: "slot-\(slot)", content: content, trigger: trigger))
        }
    }

    static func clear() { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }
}
