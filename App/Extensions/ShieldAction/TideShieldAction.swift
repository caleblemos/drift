import ManagedSettings
import UserNotifications

final class TideShieldAction: ShieldActionDelegate {
    override func handle(action: ShieldAction, for application: ApplicationToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
        respond(action, completionHandler)
    }

    override func handle(action: ShieldAction, for category: ActivityCategoryToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
        respond(action, completionHandler)
    }

    override func handle(action: ShieldAction, for webDomain: WebDomainToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
        respond(action, completionHandler)
    }

    private func respond(_ action: ShieldAction, _ done: @escaping (ShieldActionResponse) -> Void) {
        guard action == .primaryButtonPressed else { return done(.close) }
        TideStore.noteKnock()
        if #available(iOS 26.5, *) { return done(.openParentalControlsApp) }
        // Before 26.5 a lock screen can't open an app, so a notification does it.
        let content = UNMutableNotificationContent()
        content.title = "Tap to answer"
        content.body = "Say what you’ve been doing and your apps come back."
        content.categoryIdentifier = "check-in"
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "tide", content: content, trigger: nil)) { _ in done(.close) }
    }
}
