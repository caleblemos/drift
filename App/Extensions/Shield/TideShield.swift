import ManagedSettings
import ManagedSettingsUI
import UIKit

/// What a locked app shows instead of itself.
final class TideShield: ShieldConfigurationDataSource {
    override func configuration(shielding application: Application) -> ShieldConfiguration { shield }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration { shield }
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration { shield }
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration { shield }

    private var shield: ShieldConfiguration {
        let since = TideStore.load()?.rule.missed(at: .now).map { " You missed the \($0.formatted(date: .omitted, time: .shortened)) check-in." } ?? ""
        return ShieldConfiguration(
            backgroundColor: UIColor(red: 0.03, green: 0.24, blue: 0.31, alpha: 1),
            icon: UIImage(systemName: "water.waves")?.withTintColor(UIColor(red: 0.45, green: 0.88, blue: 0.84, alpha: 1), renderingMode: .alwaysOriginal),
            title: .init(text: "The tide’s in", color: .white),
            subtitle: .init(text: "Say what you’ve been doing and this comes right back.\(since)", color: UIColor(white: 1, alpha: 0.78)),
            primaryButtonLabel: .init(text: "Answer now", color: UIColor(red: 0.03, green: 0.2, blue: 0.25, alpha: 1)),
            primaryButtonBackgroundColor: .white,
            secondaryButtonLabel: .init(text: "Leave it", color: UIColor(white: 1, alpha: 0.78)))
    }
}
