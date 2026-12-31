import DeviceActivity
import DriftKit
import FamilyControls
import Foundation
import ManagedSettings

/// The lock, shared by the app and its three extensions. Which apps are chosen is known only to iOS: the app holds opaque
/// tokens, and none of this leaves the phone.
enum TideStore {
    /// Set in Config.xcconfig. The extensions carry the app's ID too.
    static let id = Bundle.main.object(forInfoDictionaryKey: "DriftID") as! String
    static let group = "group.\(id)"

    struct State: Codable {
        var rule: TideRule
        var enabled = false
        /// "Try it now": in until the next answer, whatever the time.
        var trying = false
        var apps = FamilyActivitySelection()

        var hasApps: Bool { !apps.applicationTokens.isEmpty || !apps.categoryTokens.isEmpty || !apps.webDomainTokens.isEmpty }
        func isIn(at now: Date) -> Bool { enabled && hasApps && (trying || rule.missed(at: now) != nil) }
    }

    /// Only a build signed for Screen Time has the shared folder.
    static let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    private static let defaults = UserDefaults(suiteName: group)
    private static let settings = ManagedSettingsStore(named: .init("tide"))
    private static let center = DeviceActivityCenter()
    private static let next = DeviceActivityName("next")

    static func load() -> State? {
        folder.flatMap { try? Data(contentsOf: $0.appending(path: "tide.json")) }.flatMap { try? JSONDecoder().decode(State.self, from: $0) }
    }

    static func save(_ state: State) throws {
        guard let folder else { return }
        try JSONEncoder().encode(state).write(to: folder.appending(path: "tide.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Makes the shields match the rule. Returns true when the apps have just been locked.
    @discardableResult
    static func apply(_ state: State, at now: Date = .now) -> Bool {
        let shield = settings.shield
        let was = shield.applications != nil || shield.applicationCategories != nil || shield.webDomains != nil
        guard state.isIn(at: now) else {
            if was { settings.clearAllSettings() }
            return false
        }
        let apps = state.apps
        settings.shield.applications = apps.applicationTokens.isEmpty ? nil : apps.applicationTokens
        settings.shield.webDomains = apps.webDomainTokens.isEmpty ? nil : apps.webDomainTokens
        settings.shield.applicationCategories = apps.categoryTokens.isEmpty ? nil : .specific(apps.categoryTokens)
        settings.shield.webDomainCategories = apps.categoryTokens.isEmpty ? nil : .specific(apps.categoryTokens)
        return !was
    }

    /// Books the wake-ups. One is aimed at the next deadline. iOS can miss a one-off, and allows an app 20 in all, so a
    /// spread of daily ones checks again through the day. Throws the first refusal, after trying them all.
    static func book(_ state: State, daily: Bool, at now: Date = .now) throws {
        guard state.enabled, state.hasApps else { center.stopMonitoring(); return }
        var refusal: Error?
        func start(_ name: DeviceActivityName, _ schedule: DeviceActivitySchedule) {
            do { try center.startMonitoring(name, during: schedule) } catch { refusal = refusal ?? error }
        }
        if daily {
            center.stopMonitoring()
            let slots = state.rule.profile.slots
            let step = max(1, Int((Double(slots.count) / 16).rounded(.up)))
            for slot in stride(from: 0, to: slots.count, by: step).map({ slots[$0] + state.rule.grace }) where slot + 16 < 1440 {
                start(DeviceActivityName("daily-\(slot)"), DeviceActivitySchedule(
                    intervalStart: DateComponents(hour: slot / 60, minute: slot % 60),
                    intervalEnd: DateComponents(hour: (slot + 16) / 60, minute: (slot + 16) % 60), repeats: true))
            }
        }
        center.stopMonitoring([next])
        if let deadline = state.rule.deadline(after: now) {
            let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
            start(next, DeviceActivitySchedule(
                intervalStart: Calendar.current.dateComponents(parts, from: deadline),
                intervalEnd: Calendar.current.dateComponents(parts, from: deadline.addingTimeInterval(1800)), repeats: false))
        }
        if let refusal { throw refusal }
    }

    /// The last time iOS woke Drift to check, the only sign from outside that the lock works with the app closed.
    static var woke: Date? {
        get { defaults?.object(forKey: "woke") as? Date }
        set { defaults?.set(newValue, forKey: "woke") }
    }

    /// The lock screen's button was pressed, so the app should open ready to listen.
    static func noteKnock() { defaults?.set(Date.now.timeIntervalSince1970, forKey: "knock") }

    static func takeKnock() -> Bool {
        guard let time = defaults?.object(forKey: "knock") as? Double else { return false }
        defaults?.removeObject(forKey: "knock")
        return Date.now.timeIntervalSince1970 - time < 120
    }
}
