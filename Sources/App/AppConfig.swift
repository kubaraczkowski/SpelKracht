import Foundation

/// Shared constants across the Main App, DeviceActivityMonitorExtension, and ShieldConfigurationExtension.
/// IMPORTANT: Add this file to ALL 3 Xcode targets and update bundle/group IDs to match your Apple Team.
public enum AppConfig {
    // Update these two identifiers to match your Signing & Capabilities in Xcode.
    public static let appGroupID = "group.be.perfectgenoeg.spelkracht"
    public static let cloudKitContainerID = "iCloud.be.perfectgenoeg.spelkracht"
    public static let cloudKitZoneName = "SpelKrachtFamilyZone"
    public static let keychainService = "be.perfectgenoeg.spelkracht.keychain"

    // MARK: - Default Reward Policy (Base YouTube = 0 min, resets daily at 00:00)
    public static let defaultBaseYouTubeMinutes = 0
    public static let defaultDailyCompletionMinutes = 5
    public static let defaultDailyHighAccuracyMinutes = 10
    public static let defaultHighAccuracyThreshold = 0.85
    public static let defaultWeeklyTestBonusMinutes = 20
    public static let defaultWeeklyTestPassThreshold = 0.80

    // MARK: - Shared App Group UserDefaults Keys
    public enum SharedKey {
        public static let selectionData = "sk_family_activity_selection_v1"
        public static let earnedMinutesToday = "sk_earned_minutes_today"
        public static let earnedDateISO = "sk_earned_date_iso"
        public static let isYouTubeShielded = "sk_youtube_shielded"
        public static let baseMinutes = "sk_base_minutes"
        public static let completionBonusMinutes = "sk_completion_bonus_minutes"
        public static let highAccuracyBonusMinutes = "sk_high_accuracy_bonus_minutes"
        public static let highAccuracyThreshold = "sk_high_accuracy_threshold"
        public static let weeklyBonusMinutes = "sk_weekly_bonus_minutes"
        public static let parentPIN = "sk_parent_pin"
        public static let appRole = "sk_app_role" // "child" or "parent"
        public static let familyControlsAuthMode = "sk_family_controls_auth_mode" // "child" or "individual"
        public static let sharedZoneOwnerName = "sk_shared_zone_owner_name"
        public static let geminiAPIKey = "sk_gemini_api_key"
        public static let youtubeChannelIDs = "sk_youtube_channel_ids"
        public static let resolvedYouTubeHandles = "sk_resolved_yt_handles"
        public static let lastGeminiSyncISO = "sk_last_gemini_sync_iso"
        public static let lastGeminiSyncTimestamp = "sk_last_gemini_sync_ts"
    }

    // Default starter channels (mix of tech, Belgian YouTube, football, space & challenges) — editable in Parent View.
    // Supports both `UC...` channel IDs and `@handle` strings.
    public static let defaultYouTubeChannelIDs: [String] = [
        "UCX6OQ3DkcsbYNE6H8uQQuVA", // MrBeast
        "UCY1kMZp36IQSyNx_9h4mpCg", // Mark Rober
        "UCd6vEDS3SOhWbXZrxbrf_bw", // SAMTIME
        "UCMiJRAwDNSNzuYeN2uWa0pA", // Mrwhosetheboss
        "UCBJycsmduvYEL83R_U4JriQ", // MKBHD
        "@TimonVerbeeck",           // Timon Verbeeck
        "UCWV3obpZVGgJ3j9FVhEjF2Q", // Real Madrid
        "UCtI0Hodo5o5dUb67FeUjDeA", // SpaceX (Starship)
        "UCSUu1lih2RifWkKtDOJdsBA", // NASASpaceflight (Starship)
        "UCHnyfMqiRRG1u-2MsSQLbXA"  // Veritasium
    ]

    public static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    public static var todayISO: String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
