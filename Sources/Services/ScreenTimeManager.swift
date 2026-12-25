import Foundation
import FamilyControls
import ManagedSettings
import DeviceActivity

extension DeviceActivityName {
    static var dailyYouTubeBudget: Self {
        Self("be.perfectgenoeg.spelkracht.dailyYouTubeBudget")
    }
}

extension DeviceActivityEvent.Name {
    static var youtubeQuotaReached: Self {
        Self("be.perfectgenoeg.spelkracht.youtubeQuotaReached")
    }
}

public enum FamilyControlsAuthMode: String, CaseIterable, Identifiable, Sendable {
    case child = "child"
    case individual = "individual"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .child: return "Kind (Family Sharing)"
        case .individual: return "Individueel (testmodus)"
        }
    }
}

/// Manages the 0-min base YouTube budget, dynamic bonus unlocks, and both App + Safari WebDomain shielding.
@MainActor
final class ScreenTimeManager: ObservableObject {
    static let shared = ScreenTimeManager()

    @Published var selection = FamilyActivitySelection()
    @Published var earnedMinutesToday: Int = 0
    @Published var isYouTubeShielded: Bool = true
    @Published var authorizationStatus: AuthorizationStatus = .notDetermined

    private let store = ManagedSettingsStore()
    private let activityCenter = DeviceActivityCenter()
    private let defaults = AppConfig.sharedDefaults

    private init() {
        loadSelection()
        refreshDailyResetIfNeeded()
        refreshAuthorizationStatus()
    }

    // MARK: - Authorization

    func refreshAuthorizationStatus() {
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
    }

    var authorizationStatusLabel: String {
        switch authorizationStatus {
        case .approved, .approvedWithDataAccess: return "Goedgekeurd"
        case .denied: return "Geweigerd"
        case .notDetermined: return "Niet ingesteld"
        @unknown default: return "Onbekend"
        }
    }

    func requestAuthorization(mode: FamilyControlsAuthMode) async throws {
        switch mode {
        case .child:
            try await AuthorizationCenter.shared.requestAuthorization(for: .child)
        case .individual:
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        }
        refreshAuthorizationStatus()
        saveSelectionAndEnforceCurrentBudget()
    }

    func requestChildAuthorization() async throws {
        try await requestAuthorization(mode: .child)
    }

    // MARK: - Selection Persistence (Shared with Extensions via App Group)

    func loadSelection() {
        if let data = defaults.data(forKey: AppConfig.SharedKey.selectionData),
           let decoded = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) {
            selection = decoded
        }
    }

    func saveSelectionAndEnforceCurrentBudget() {
        if let data = try? JSONEncoder().encode(selection) {
            defaults.set(data, forKey: AppConfig.SharedKey.selectionData)
        }
        if earnedMinutesToday <= 0 {
            applyShield()
        } else {
            scheduleUsageThresholdAndUnlock(totalMinutesAllowedToday: earnedMinutesToday)
        }
    }

    // MARK: - Daily Reset & Reward Granting

    func refreshDailyResetIfNeeded() {
        let today = AppConfig.todayISO
        let storedDate = defaults.string(forKey: AppConfig.SharedKey.earnedDateISO)

        if storedDate != today {
            defaults.set(today, forKey: AppConfig.SharedKey.earnedDateISO)
            defaults.set(AppConfig.defaultBaseYouTubeMinutes, forKey: AppConfig.SharedKey.earnedMinutesToday)
            earnedMinutesToday = AppConfig.defaultBaseYouTubeMinutes
            applyShield()
            scheduleMidnightResetSchedule(thresholdMinutes: nil)
        } else {
            earnedMinutesToday = defaults.integer(forKey: AppConfig.SharedKey.earnedMinutesToday)
            isYouTubeShielded = defaults.bool(forKey: AppConfig.SharedKey.isYouTubeShielded)
        }
    }

    /// Grants daily drill reward (idempotent upgrade: e.g., if +5 was granted, improving to >=85% upgrades to +10).
    /// Returns the delta of newly unlocked minutes.
    @discardableResult
    func grantDailyDrillReward(minutes: Int) -> Int {
        refreshDailyResetIfNeeded()
        let delta = max(0, minutes - earnedMinutesToday)
        guard delta > 0 else { return 0 }
        return addBonusMinutes(delta)
    }

    /// Adds cumulative bonus minutes (e.g., Weektoets +20 min or Parent manual override).
    @discardableResult
    func addBonusMinutes(_ minutes: Int) -> Int {
        refreshDailyResetIfNeeded()
        guard minutes > 0 else { return 0 }
        earnedMinutesToday += minutes
        defaults.set(earnedMinutesToday, forKey: AppConfig.SharedKey.earnedMinutesToday)
        scheduleUsageThresholdAndUnlock(totalMinutesAllowedToday: earnedMinutesToday)
        return minutes
    }

    // MARK: - Shielding & DeviceActivity Scheduling

    func applyShield() {
        store.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
        // Shield web domains (youtube.com, m.youtube.com) to close the Safari workaround!
        store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
        if !selection.categoryTokens.isEmpty {
            store.shield.applicationCategories = .specific(selection.categoryTokens)
            store.shield.webDomainCategories = .specific(selection.categoryTokens)
        }
        isYouTubeShielded = true
        defaults.set(true, forKey: AppConfig.SharedKey.isYouTubeShielded)
    }

    private func removeShield() {
        store.shield.applications = nil
        store.shield.webDomains = nil
        store.shield.applicationCategories = nil
        store.shield.webDomainCategories = nil
        isYouTubeShielded = false
        defaults.set(false, forKey: AppConfig.SharedKey.isYouTubeShielded)
    }

    private func scheduleUsageThresholdAndUnlock(totalMinutesAllowedToday: Int) {
        removeShield()
        scheduleMidnightResetSchedule(thresholdMinutes: totalMinutesAllowedToday)
    }

    private func scheduleMidnightResetSchedule(thresholdMinutes: Int?) {
        let schedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: 0, minute: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59, second: 59),
            repeats: true
        )

        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        if let mins = thresholdMinutes, mins > 0,
           (!selection.applicationTokens.isEmpty || !selection.webDomainTokens.isEmpty || !selection.categoryTokens.isEmpty) {
            events[.youtubeQuotaReached] = DeviceActivityEvent(
                applications: selection.applicationTokens,
                categories: selection.categoryTokens,
                webDomains: selection.webDomainTokens,
                threshold: DateComponents(minute: mins)
            )
        }

        activityCenter.stopMonitoring([.dailyYouTubeBudget])
        do {
            try activityCenter.startMonitoring(.dailyYouTubeBudget, during: schedule, events: events)
        } catch {
            print("[ScreenTimeManager] Failed to start DeviceActivity monitoring: \(error)")
        }
    }
}
