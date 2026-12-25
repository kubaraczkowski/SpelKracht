import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Add this file ONLY to the `SpelKrachtShield` (Shield Configuration Extension) target,
/// along with `AppConfig.swift`.
class ShieldConfigurationExtension: ShieldConfigurationDataSource {

    override func configuration(shielding application: Application) -> ShieldConfiguration {
        makeShieldConfig(targetName: application.localizedDisplayName ?? "YouTube")
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        makeShieldConfig(targetName: application.localizedDisplayName ?? "YouTube")
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        makeShieldConfig(targetName: webDomain.domain ?? "YouTube")
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        makeShieldConfig(targetName: webDomain.domain ?? "YouTube")
    }

    private func makeShieldConfig(targetName: String) -> ShieldConfiguration {
        let earned = AppConfig.sharedDefaults.integer(forKey: AppConfig.SharedKey.earnedMinutesToday)
        let subtitle: String
        if earned == 0 {
            subtitle = "Je hebt vandaag nog 0 min verdiend. Werk je SpelKracht-drill (5 min) af om tot +10 min op \(targetName) vrij te spelen!"
        } else {
            subtitle = "Je \(earned) verdiende minuten voor vandaag zijn op. Haal je Weektoets voor +20 min bonus of probeer morgen opnieuw!"
        }

        return ShieldConfiguration(
            backgroundBlurStyle: .systemThickMaterialDark,
            backgroundColor: UIColor(red: 0.08, green: 0.09, blue: 0.14, alpha: 0.95),
            icon: UIImage(systemName: "bolt.shield.fill"),
            title: ShieldConfiguration.Label(
                text: "\(targetName) staat op pauze",
                color: .white
            ),
            subtitle: ShieldConfiguration.Label(
                text: subtitle,
                color: .lightGray
            ),
            primaryButtonLabel: ShieldConfiguration.Label(
                text: "Sluit & open SpelKracht",
                color: .white
            ),
            primaryButtonBackgroundColor: .systemIndigo
        )
    }
}
