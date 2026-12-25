import Foundation
import CloudKit
import SwiftData

public struct RemoteDailySummary: Identifiable, Sendable {
    public var id: String { dateISO }
    public let dateISO: String
    public let completedDailyDrill: Bool
    public let dailyAccuracy: Double
    public let earnedMinutes: Int
    public let weakestRules: [String]
}

public struct RemoteRuleMastery: Identifiable, Sendable {
    public var id: String { ruleId }
    public let ruleId: String
    public let category: String
    public let title: String
    public let masteryScore: Double
    public let totalAttempts: Int
    public let correctAttempts: Int
    public let isStealthBoosted: Bool
}

/// Syncs Daily Summaries + Rule Mastery Snapshots (Child -> Parent) and Stealth Boosts (Parent -> Child)
/// across two separate Apple IDs using a shared CloudKit custom zone (`SpelKrachtFamilyZone`).
///
/// Uses `recordZoneChanges` instead of `CKQuery` so it works out-of-the-box without requiring
/// manual `recordName` / field QUERYABLE indexes in the CloudKit Console.
@MainActor
final class CloudKitSyncService: ObservableObject {
    static let shared = CloudKitSyncService()

    @Published var lastSyncStatus: String = "Nog niet gesynchroniseerd"
    @Published var isSyncing: Bool = false
    @Published var isLinkedToChildZone: Bool = false
    @Published var remoteSummaries: [RemoteDailySummary] = []
    @Published var remoteRuleMasteries: [RemoteRuleMastery] = []

    private let container: CKContainer
    private let childZoneID = CKRecordZone.ID(zoneName: AppConfig.cloudKitZoneName, ownerName: CKCurrentUserDefaultName)

    var ckContainer: CKContainer { container }

    private init() {
        self.container = CKContainer(identifier: AppConfig.cloudKitContainerID)
        if let owner = AppConfig.sharedDefaults.string(forKey: AppConfig.SharedKey.sharedZoneOwnerName), !owner.isEmpty {
            self.isLinkedToChildZone = true
        }
    }

    private var isParentRole: Bool {
        (AppConfig.sharedDefaults.string(forKey: AppConfig.SharedKey.appRole) ?? "child") == "parent"
    }

    // MARK: - Zone Setup & Sharing (Child <-> Parent)

    func ensureFamilyZoneExists() async throws {
        let zone = CKRecordZone(zoneID: childZoneID)
        _ = try await container.privateCloudDatabase.save(zone)
    }

    /// Creates or fetches the Read/Write zone-wide CKShare so the Parent can accept it on their own iPhone.
    func createZoneShare() async throws -> CKShare {
        try await ensureFamilyZoneExists()
        let shareRecordID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: childZoneID)
        if let existing = try? await container.privateCloudDatabase.record(for: shareRecordID) as? CKShare {
            return existing
        }

        let share = CKShare(recordZoneID: childZoneID)
        share[CKShare.SystemFieldKey.title] = "SpelKracht Gezinssync" as CKRecordValue
        share.publicPermission = .none
        let saved = try await container.privateCloudDatabase.save(share)
        return (saved as? CKShare) ?? share
    }

    /// Accepts an incoming CloudKit share invitation on the Parent's iPhone.
    func handleAcceptedShare(_ metadata: CKShare.Metadata) async {
        isSyncing = true
        defer { isSyncing = false }
        do {
            _ = try await container.accept(metadata)
            let ownerName = metadata.share.recordID.zoneID.ownerName
            if !ownerName.isEmpty {
                AppConfig.sharedDefaults.set(ownerName, forKey: AppConfig.SharedKey.sharedZoneOwnerName)
            }
            AppConfig.sharedDefaults.set("parent", forKey: AppConfig.SharedKey.appRole)
            isLinkedToChildZone = true
            lastSyncStatus = "Gezinsdeling gekoppeld!"
            await fetchRemoteParentDashboard()
        } catch {
            lastSyncStatus = "Fout bij accepteren deling: \(error.localizedDescription)"
        }
    }

    private func resolveSharedZoneID() async throws -> CKRecordZone.ID? {
        let zones = try await container.sharedCloudDatabase.allRecordZones()
        if let found = zones.first(where: { $0.zoneID.zoneName == AppConfig.cloudKitZoneName })?.zoneID {
            AppConfig.sharedDefaults.set(found.ownerName, forKey: AppConfig.SharedKey.sharedZoneOwnerName)
            isLinkedToChildZone = true
            return found
        }
        if let cachedOwner = AppConfig.sharedDefaults.string(forKey: AppConfig.SharedKey.sharedZoneOwnerName),
           !cachedOwner.isEmpty {
            return CKRecordZone.ID(zoneName: AppConfig.cloudKitZoneName, ownerName: cachedOwner)
        }
        isLinkedToChildZone = false
        return nil
    }

    /// Fetches all records in a custom zone using `recordZoneChanges` (no CKQuery indexes needed!).
    private func fetchAllRecords(in zoneID: CKRecordZone.ID, from database: CKDatabase) async throws -> [CKRecord] {
        var collected: [CKRecord] = []
        var token: CKServerChangeToken? = nil
        var moreComing = true

        while moreComing {
            let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
            for (_, result) in changes.modificationResultsByID {
                if case .success(let modification) = result {
                    collected.append(modification.record)
                }
            }
            token = changes.changeToken
            moreComing = changes.moreComing
        }

        return collected
    }

    // MARK: - Child -> Parent: Push Daily Summary + Rule Mastery Snapshots

    func pushDailySummary(context: ModelContext) async {
        guard !isParentRole else { return }
        isSyncing = true
        defer { isSyncing = false }

        let today = AppConfig.todayISO
        let rewardDesc = FetchDescriptor<DailyRewardState>(predicate: #Predicate { $0.dateISO == today })
        let reward = try? context.fetch(rewardDesc).first
        let masteries = (try? context.fetch(FetchDescriptor<RuleMastery>())) ?? []

        let weakestRules = masteries
            .sorted { $0.masteryScore < $1.masteryScore }
            .prefix(3)
            .map { "\($0.title) (\(Int($0.masteryScore * 100))%)" }

        var recordsToSave: [CKRecord] = []

        // Always sync today's summary (even if 0 drills yet, so Parent sees the connection works!)
        let summaryID = CKRecord.ID(recordName: "summary_\(today)", zoneID: childZoneID)
        let summaryRecord = CKRecord(recordType: "DailySummary", recordID: summaryID)
        summaryRecord["dateISO"] = today as CKRecordValue
        summaryRecord["completedDailyDrill"] = ((reward?.completedDailyDrill ?? false) ? 1 : 0) as CKRecordValue
        summaryRecord["dailyAccuracy"] = (reward?.dailyFirstTryAccuracy ?? 0) as CKRecordValue
        summaryRecord["earnedMinutes"] = (reward?.earnedYouTubeMinutes ?? ScreenTimeManager.shared.earnedMinutesToday) as CKRecordValue
        summaryRecord["weakestRules"] = weakestRules as CKRecordValue
        recordsToSave.append(summaryRecord)

        // Sync per-rule mastery snapshots for Parent stats view
        for rule in masteries {
            let ruleRecordID = CKRecord.ID(recordName: "rule_\(rule.ruleId)", zoneID: childZoneID)
            let ruleRecord = CKRecord(recordType: "RuleMasterySnapshot", recordID: ruleRecordID)
            ruleRecord["ruleId"] = rule.ruleId as CKRecordValue
            ruleRecord["category"] = rule.category as CKRecordValue
            ruleRecord["title"] = rule.title as CKRecordValue
            ruleRecord["masteryScore"] = rule.masteryScore as CKRecordValue
            ruleRecord["totalAttempts"] = rule.totalAttempts as CKRecordValue
            ruleRecord["correctAttempts"] = rule.correctAttempts as CKRecordValue
            ruleRecord["isStealthBoosted"] = (rule.isStealthBoosted ? 1 : 0) as CKRecordValue
            recordsToSave.append(ruleRecord)
        }

        do {
            try await ensureFamilyZoneExists()
            _ = try await container.privateCloudDatabase.modifyRecords(
                saving: recordsToSave,
                deleting: [],
                savePolicy: .changedKeys
            )
            lastSyncStatus = "Gesynchroniseerd (\(today))"
        } catch {
            lastSyncStatus = "iCloud sync fout: \(error.localizedDescription)"
        }
    }

    // MARK: - Parent: Fetch Child Summaries & Rule Masteries from Shared Zone

    func fetchRemoteParentDashboard() async {
        guard isParentRole else { return }
        isSyncing = true
        defer { isSyncing = false }

        do {
            guard let sharedZone = try await resolveSharedZoneID() else {
                lastSyncStatus = "Nog niet gekoppeld — open de deellink vanaf de kind-iPhone."
                return
            }

            let records = try await fetchAllRecords(in: sharedZone, from: container.sharedCloudDatabase)

            var parsedSummaries: [RemoteDailySummary] = []
            var parsedRules: [RemoteRuleMastery] = []
            var boostedRuleIds = Set<String>()

            for record in records {
                switch record.recordType {
                case "DailySummary":
                    guard let dateISO = record["dateISO"] as? String else { continue }
                    let completed = (record["completedDailyDrill"] as? Int ?? 0) == 1
                    let accuracy = record["dailyAccuracy"] as? Double ?? 0
                    let earned = record["earnedMinutes"] as? Int ?? 0
                    let weak = record["weakestRules"] as? [String] ?? []
                    parsedSummaries.append(RemoteDailySummary(
                        dateISO: dateISO,
                        completedDailyDrill: completed,
                        dailyAccuracy: accuracy,
                        earnedMinutes: earned,
                        weakestRules: weak
                    ))
                case "RuleMasterySnapshot":
                    guard let ruleId = record["ruleId"] as? String,
                          let title = record["title"] as? String else { continue }
                    parsedRules.append(RemoteRuleMastery(
                        ruleId: ruleId,
                        category: record["category"] as? String ?? "Overig",
                        title: title,
                        masteryScore: record["masteryScore"] as? Double ?? 0.45,
                        totalAttempts: record["totalAttempts"] as? Int ?? 0,
                        correctAttempts: record["correctAttempts"] as? Int ?? 0,
                        isStealthBoosted: (record["isStealthBoosted"] as? Int ?? 0) == 1
                    ))
                case "StealthBoost":
                    if (record["active"] as? Int ?? 0) == 1, let rId = record["ruleId"] as? String {
                        boostedRuleIds.insert(rId)
                    }
                default:
                    break
                }
            }

            // Reflect any newly pushed Stealth Boosts in the parent rule list immediately
            let mergedRules = parsedRules.map { rule in
                RemoteRuleMastery(
                    ruleId: rule.ruleId,
                    category: rule.category,
                    title: rule.title,
                    masteryScore: rule.masteryScore,
                    totalAttempts: rule.totalAttempts,
                    correctAttempts: rule.correctAttempts,
                    isStealthBoosted: rule.isStealthBoosted || boostedRuleIds.contains(rule.ruleId)
                )
            }

            remoteSummaries = parsedSummaries.sorted { $0.dateISO > $1.dateISO }
            remoteRuleMasteries = mergedRules.sorted { $0.masteryScore < $1.masteryScore }
            isLinkedToChildZone = true
            lastSyncStatus = "Bijgewerkt (\(remoteSummaries.count) dagen, \(remoteRuleMasteries.count) regels)"
        } catch {
            lastSyncStatus = "iCloud ophalen mislukt: \(error.localizedDescription)"
        }
    }

    func fetchRemoteDailySummaries() async {
        await fetchRemoteParentDashboard()
    }

    // MARK: - Parent -> Child: Push & Pull Stealth Boosts

    func pushStealthBoost(_ boost: StealthBoost) async {
        do {
            let targetDB: CKDatabase
            let targetZoneID: CKRecordZone.ID

            if isParentRole {
                guard let sharedZone = try await resolveSharedZoneID() else {
                    lastSyncStatus = "Stealth Boost lokaal opgeslagen (nog niet gekoppeld aan kind-iPhone)"
                    return
                }
                targetDB = container.sharedCloudDatabase
                targetZoneID = sharedZone
            } else {
                try await ensureFamilyZoneExists()
                targetDB = container.privateCloudDatabase
                targetZoneID = childZoneID
            }

            let recordID = CKRecord.ID(recordName: "boost_\(boost.boostId)", zoneID: targetZoneID)
            let record = CKRecord(recordType: "StealthBoost", recordID: recordID)
            record["boostId"] = boost.boostId as CKRecordValue
            if let ruleId = boost.ruleId { record["ruleId"] = ruleId as CKRecordValue }
            if let target = boost.targetWord { record["targetWord"] = target as CKRecordValue }
            if let wrong = boost.commonMistake { record["commonMistake"] = wrong as CKRecordValue }
            record["active"] = (boost.active ? 1 : 0) as CKRecordValue

            _ = try await targetDB.modifyRecords(
                saving: [record],
                deleting: [],
                savePolicy: .changedKeys
            )
            lastSyncStatus = "Stealth Boost verzonden"
            if isParentRole {
                await fetchRemoteParentDashboard()
            }
        } catch {
            lastSyncStatus = "Stealth Boost fout: \(error.localizedDescription)"
        }
    }

    func boostRuleFromParent(ruleId: String) async {
        let boost = StealthBoost(boostId: "ruleboost_\(ruleId)", ruleId: ruleId, active: true)
        await pushStealthBoost(boost)
    }

    func pullParentUpdates(context: ModelContext) async {
        guard !isParentRole else {
            await fetchRemoteParentDashboard()
            return
        }

        do {
            let records = try await fetchAllRecords(in: childZoneID, from: container.privateCloudDatabase)
            for record in records where record.recordType == "StealthBoost" {
                guard (record["active"] as? Int ?? 0) == 1,
                      let boostId = record["boostId"] as? String else { continue }

                let existing = FetchDescriptor<StealthBoost>(predicate: #Predicate { $0.boostId == boostId })
                if ((try? context.fetch(existing)) ?? []).isEmpty {
                    let ruleId = record["ruleId"] as? String
                    let targetWord = record["targetWord"] as? String
                    let wrong = record["commonMistake"] as? String

                    let boost = StealthBoost(
                        boostId: boostId,
                        ruleId: ruleId,
                        targetWord: targetWord,
                        commonMistake: wrong
                    )
                    context.insert(boost)

                    if let rId = ruleId {
                        let ruleDesc = FetchDescriptor<RuleMastery>(predicate: #Predicate { $0.ruleId == rId })
                        if let mastery = try? context.fetch(ruleDesc).first {
                            mastery.isStealthBoosted = true
                        }
                    }

                    if let targetWord, !targetWord.isEmpty {
                        let mistake = PersonalMistake(
                            wrongSpelling: wrong ?? "fout",
                            correctSpelling: targetWord,
                            contextSentence: "",
                            ruleId: ruleId ?? "basis.g_ch",
                            addedByParent: true
                        )
                        context.insert(mistake)
                        SpacedRepetitionEngine.createExercise(from: mistake, context: context)
                    }
                }
            }
            try? context.save()
        } catch {
            // Silently ignore when offline or before zone is created on first share/sync.
        }
    }
}
