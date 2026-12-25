import Foundation
import DeviceActivity
import ManagedSettings
import FamilyControls

/// Add this file ONLY to the `SpelKrachtMonitor` (Device Activity Monitor Extension) target,
/// along with `AppConfig.swift`.
class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    private let store = ManagedSettingsStore()
    private let defaults = AppConfig.sharedDefaults

    /// Runs automatically at 00:00 every night to enforce the 0-minute base YouTube budget for the new day.
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        let today = AppConfig.todayISO
        if defaults.string(forKey: AppConfig.SharedKey.earnedDateISO) != today {
            defaults.set(today, forKey: AppConfig.SharedKey.earnedDateISO)
            defaults.set(AppConfig.defaultBaseYouTubeMinutes, forKey: AppConfig.SharedKey.earnedMinutesToday)
            applyStoredShield()
        }
    }

    /// Runs automatically when cumulative YouTube (app + Safari webDomain) usage hits `earnedMinutesToday`.
    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        applyStoredShield()
    }

    private func applyStoredShield() {
        guard let data = defaults.data(forKey: AppConfig.SharedKey.selectionData),
              let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else {
            return
        }
        store.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
        store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
        if !selection.categoryTokens.isEmpty {
            store.shield.applicationCategories = .specific(selection.categoryTokens)
            store.shield.webDomainCategories = .specific(selection.categoryTokens)
        }
        defaults.set(true, forKey: AppConfig.SharedKey.isYouTubeShielded)
    }
}
