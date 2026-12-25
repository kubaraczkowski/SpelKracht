import SwiftUI
import SwiftData
import FamilyControls
import CloudKit
import UIKit

struct ParentPortalView: View {
    let isStandaloneParentMode: Bool

    @Environment(\.modelContext) private var context
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @EnvironmentObject private var cloudSync: CloudKitSyncService

    @Query(sort: \RuleMastery.masteryScore) private var masteries: [RuleMastery]
    @Query(sort: \DailyRewardState.dateISO, order: .reverse) private var rewardHistory: [DailyRewardState]

    @AppStorage(AppConfig.SharedKey.appRole, store: AppConfig.sharedDefaults)
    private var appRole: String = "child"
    @AppStorage(AppConfig.SharedKey.familyControlsAuthMode, store: AppConfig.sharedDefaults)
    private var authModeRaw: String = FamilyControlsAuthMode.child.rawValue
    @AppStorage(AppConfig.SharedKey.completionBonusMinutes, store: AppConfig.sharedDefaults)
    private var completionBonusMinutes: Int = AppConfig.defaultDailyCompletionMinutes
    @AppStorage(AppConfig.SharedKey.highAccuracyBonusMinutes, store: AppConfig.sharedDefaults)
    private var highAccuracyBonusMinutes: Int = AppConfig.defaultDailyHighAccuracyMinutes
    @AppStorage(AppConfig.SharedKey.weeklyBonusMinutes, store: AppConfig.sharedDefaults)
    private var weeklyBonusMinutes: Int = AppConfig.defaultWeeklyTestBonusMinutes

    @State private var isUnlocked = false
    @State private var pinInput = ""
    @State private var newPINInput = ""
    @State private var confirmPINInput = ""
    @State private var geminiAPIKeyInput = ""
    @State private var showActivityPicker = false
    @State private var stealthWrong = ""
    @State private var stealthCorrect = ""
    @State private var stealthRuleId = "basis.g_ch"
    @State private var channelInput = AppConfig.defaultYouTubeChannelIDs.joined(separator: ",")
    @State private var statusMessage: String?
    @State private var isGeneratingAI = false
    @State private var isPreparingShare = false
    @State private var shareSheetPayload: CloudSharePayload?

    private struct CloudSharePayload: Identifiable {
        let id = UUID()
        let share: CKShare
        let container: CKContainer
    }

    private var selectedAuthMode: FamilyControlsAuthMode {
        FamilyControlsAuthMode(rawValue: authModeRaw) ?? .child
    }

    var body: some View {
        Group {
            if isStandaloneParentMode || isUnlocked {
                unlockedContent
            } else {
                pinLockView
            }
        }
        .navigationTitle(isStandaloneParentMode ? "Instellingen" : "Ouderportaal")
        .onAppear {
            geminiAPIKeyInput = KeychainStore.loadKeychainGeminiAPIKey()
            let legacyDefaults: Set<[String]> = [
                ["UCX6OQ3DkcsbYNE6H8uQQuVA", "UCY1kMZp36IQSyNx_9h4mpCg"],
                [
                    "UCX6OQ3DkcsbYNE6H8uQQuVA", "UCY1kMZp36IQSyNx_9h4mpCg",
                    "UCd6vEDS3SOhWbXZrxbrf_bw", "UCMiJRAwDNSNzuYeN2uWa0pA",
                    "UCBJycsmduvYEL83R_U4JriQ", "@TimonVerbeeck",
                    "UCWV3obpZVGgJ3j9FVhEjF2Q", "UCtI0Hodo5o5dUb67FeUjDeA",
                    "UCSUu1lih2RifWkKtDOJdsBA", "UCB_qr75-ydFVKSF9Dmo6izg",
                    "UCHnyfMqiRRG1u-2MsSQLbXA"
                ]
            ]
            if let savedChannels = AppConfig.sharedDefaults.stringArray(forKey: AppConfig.SharedKey.youtubeChannelIDs),
               !savedChannels.isEmpty,
               !legacyDefaults.contains(savedChannels) {
                let filtered = savedChannels.filter { $0 != "UCB_qr75-ydFVKSF9Dmo6izg" }
                channelInput = filtered.joined(separator: ",")
                if filtered != savedChannels {
                    AppConfig.sharedDefaults.set(filtered, forKey: AppConfig.SharedKey.youtubeChannelIDs)
                }
            } else {
                channelInput = AppConfig.defaultYouTubeChannelIDs.joined(separator: ",")
                AppConfig.sharedDefaults.set(AppConfig.defaultYouTubeChannelIDs, forKey: AppConfig.SharedKey.youtubeChannelIDs)
            }
            screenTime.refreshAuthorizationStatus()
        }
        .sheet(item: $shareSheetPayload) { payload in
            CloudSharingSheet(share: payload.share, container: payload.container)
        }
    }

    // MARK: - PIN Gate

    private var pinLockView: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 52))
                .foregroundStyle(.indigo)
            Text("Ouder-PIN vereist")
                .font(.title2.bold())
            SecureField("PIN", text: $pinInput)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.title3.monospacedDigit())
                .padding()
                .frame(maxWidth: 200)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))

            Button("Ontgrendel") {
                if pinInput == KeychainStore.loadParentPIN() {
                    isUnlocked = true
                    pinInput = ""
                    statusMessage = nil
                } else {
                    statusMessage = "Verkeerde PIN (standaard: 1234)"
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.indigo)

            if let msg = statusMessage {
                Text(msg).font(.caption).foregroundStyle(.red)
            }
        }
        .padding()
    }

    // MARK: - Parent Controls

    private var unlockedContent: some View {
        Form {
            if appRole == "parent" {
                remoteWeeklyDigestSection
            } else {
                localWeeklyDigestSection
            }

            if appRole != "parent" {
                Section("Schermtijd & YouTube (Basis = 0 min)") {
                    LabeledContent("Autorisatiestatus", value: screenTime.authorizationStatusLabel)

                    Picker("Autorisatiemodus", selection: $authModeRaw) {
                        ForEach(FamilyControlsAuthMode.allCases) { mode in
                            Text(mode.displayTitle).tag(mode.rawValue)
                        }
                    }

                    Button("1. Authoriseer Schermtijd (\(selectedAuthMode.displayTitle))") {
                        Task {
                            do {
                                try await screenTime.requestAuthorization(mode: selectedAuthMode)
                                statusMessage = "Schermtijd geautoriseerd (\(selectedAuthMode.displayTitle))!"
                            } catch {
                                statusMessage = "Fout bij autorisatie: \(error.localizedDescription)"
                            }
                        }
                    }

                    Button("2. Kies YouTube App + youtube.com") {
                        showActivityPicker = true
                    }
                    .familyActivityPicker(isPresented: $showActivityPicker, selection: $screenTime.selection)
                    .onChange(of: screenTime.selection) { _, _ in
                        screenTime.saveSelectionAndEnforceCurrentBudget()
                    }

                    Stepper("Drill afwerken: +\(completionBonusMinutes) min", value: $completionBonusMinutes, in: 1...30)
                    Stepper("Drill ≥ 85%: +\(highAccuracyBonusMinutes) min", value: $highAccuracyBonusMinutes, in: 5...45)
                    Stepper("Weektoets ≥ 80%: +\(weeklyBonusMinutes) min", value: $weeklyBonusMinutes, in: 5...60)

                    Button("Nood-ontgrendel +10 min (Ouder)", role: .none) {
                        _ = screenTime.addBonusMinutes(10)
                        statusMessage = "+10 min handmatig toegevoegd."
                    }
                }
            }

            Section("Stealth Boost (Stil oefenwoorden toevoegen)") {
                TextField("Geziene fout (bv. tog)", text: $stealthWrong)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                TextField("Juiste woord (bv. toch)", text: $stealthCorrect)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)

                Picker("Regel boosten", selection: $stealthRuleId) {
                    ForEach(masteries) { rule in
                        Text(rule.title).tag(rule.ruleId)
                    }
                }

                Button("Voeg stil toe aan zijn wachtrij") {
                    addStealthBoost()
                }
                .disabled(stealthCorrect.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if appRole != "parent" {
                Section("YouTube RSS + Gemini Zinnengenerator") {
                    if KeychainStore.hasBundledGeminiAPIKey && geminiAPIKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Label("Ingebouwde Gemini API key actief", systemImage: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }

                    SecureField(
                        KeychainStore.hasBundledGeminiAPIKey
                            ? "Optionele overschrijving (Keychain)"
                            : "Gemini API Key (opgeslagen in Keychain)",
                        text: $geminiAPIKeyInput
                    )
                    .onChange(of: geminiAPIKeyInput) { _, newValue in
                        KeychainStore.saveGeminiAPIKey(newValue)
                    }

                    TextField("YouTube Channel IDs of @handles (komma-gescheiden)", text: $channelInput)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)

                    Button("Herstel standaardkanalen (10 kanalen)") {
                        channelInput = AppConfig.defaultYouTubeChannelIDs.joined(separator: ",")
                        AppConfig.sharedDefaults.set(AppConfig.defaultYouTubeChannelIDs, forKey: AppConfig.SharedKey.youtubeChannelIDs)
                        statusMessage = "10 YouTube-kanalen ingesteld."
                    }
                    .font(.caption)

                    Button {
                        Task { await refreshYouTubeSentences() }
                    } label: {
                        if isGeneratingAI {
                            ProgressView()
                        } else {
                            Label("Genereer nieuwe YouTube-zinnen", systemImage: "sparkles")
                        }
                    }
                    .disabled(KeychainStore.loadGeminiAPIKey().isEmpty || isGeneratingAI)
                }
            }

            Section("CloudKit Ouder ↔ Kind Sync") {
                Picker("App-rol op deze iPhone", selection: $appRole) {
                    Text("Kind-iPhone").tag("child")
                    Text("Ouder-iPhone").tag("parent")
                }

                if appRole == "child" {
                    Button {
                        Task { await prepareAndPresentShare() }
                    } label: {
                        if isPreparingShare {
                            ProgressView()
                        } else {
                            Label("Deel met Ouder-iPhone", systemImage: "person.badge.plus")
                        }
                    }
                    .disabled(isPreparingShare)

                    Text("Stuur deze link naar de Ouder-iPhone en open hem daar om statistieken en Stealth Boosts te koppelen.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button("Sync nu met iCloud") {
                    Task {
                        if appRole == "parent" {
                            await cloudSync.fetchRemoteParentDashboard()
                        } else {
                            await cloudSync.pushDailySummary(context: context)
                            await cloudSync.pullParentUpdates(context: context)
                        }
                        statusMessage = cloudSync.lastSyncStatus
                    }
                }

                Text(cloudSync.lastSyncStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Ouder-PIN wijzigen (Keychain)") {
                SecureField("Nieuwe PIN (min. 4 cijfers)", text: $newPINInput)
                    .keyboardType(.numberPad)
                SecureField("Bevestig nieuwe PIN", text: $confirmPINInput)
                    .keyboardType(.numberPad)

                Button("Bewaar nieuwe PIN") {
                    updateParentPIN()
                }
                .disabled(newPINInput.count < 4 || confirmPINInput.isEmpty)
            }

            if let msg = statusMessage {
                Section("Status") {
                    Text(msg).font(.footnote)
                }
            }
        }
    }

    // MARK: - Digest Sections

    private var localWeeklyDigestSection: some View {
        Section("Weekoverzicht (Laatste 7 dagen)") {
            let last7 = rewardHistory.prefix(7)
            let practicedDays = last7.filter(\.completedDailyDrill).count
            LabeledContent("Dagen geoefend", value: "\(practicedDays) / 7")
            LabeledContent("YouTube vandaag verdiend", value: "\(screenTime.earnedMinutesToday) min")
            if let weakest = masteries.first {
                LabeledContent("Zwakste regel", value: "\(weakest.title) (\(Int(weakest.masteryScore * 100))%)")
            }
        }
    }

    private var remoteWeeklyDigestSection: some View {
        Section("Weekoverzicht kind (iCloud)") {
            let last7 = cloudSync.remoteSummaries.prefix(7)
            if last7.isEmpty {
                Text("Nog geen gegevens ontvangen. Accepteer de deellink vanaf de kind-iPhone en tik op 'Sync nu met iCloud'.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                let practicedDays = last7.filter(\.completedDailyDrill).count
                let totalMinutes = last7.reduce(0) { $0 + $1.earnedMinutes }
                LabeledContent("Dagen geoefend", value: "\(practicedDays) / 7")
                LabeledContent("YouTube verdiend (7d)", value: "\(totalMinutes) min")

                if let latest = last7.first {
                    LabeledContent("Laatste activiteit", value: latest.dateISO)
                    LabeledContent("Nauwkeurigheid", value: "\(Int(latest.dailyAccuracy * 100))%")
                    if !latest.weakestRules.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Zwakste regels")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(latest.weakestRules, id: \.self) { ruleText in
                                Text("• \(ruleText)")
                                    .font(.footnote)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func updateParentPIN() {
        let trimmed = newPINInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4, trimmed == confirmPINInput else {
            statusMessage = "PIN's komen niet overeen (minstens 4 cijfers)."
            return
        }
        KeychainStore.saveParentPIN(trimmed)
        newPINInput = ""
        confirmPINInput = ""
        statusMessage = "Ouder-PIN veilig opgeslagen in Keychain."
    }

    private func prepareAndPresentShare() async {
        isPreparingShare = true
        defer { isPreparingShare = false }
        do {
            let share = try await cloudSync.createZoneShare()
            shareSheetPayload = CloudSharePayload(share: share, container: cloudSync.ckContainer)
        } catch {
            statusMessage = "Kon iCloud-deling niet starten: \(error.localizedDescription)"
        }
    }

    private func addStealthBoost() {
        let trimmedCorrect = stealthCorrect.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedWrong = stealthWrong.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCorrect.isEmpty else { return }

        if let rule = masteries.first(where: { $0.ruleId == stealthRuleId }) {
            rule.isStealthBoosted = true
        }
        let mistake = PersonalMistake(
            wrongSpelling: trimmedWrong.isEmpty ? "fout" : trimmedWrong,
            correctSpelling: trimmedCorrect,
            contextSentence: "",
            ruleId: stealthRuleId,
            addedByParent: true
        )
        context.insert(mistake)
        SpacedRepetitionEngine.createExercise(from: mistake, context: context)

        let boost = StealthBoost(
            ruleId: stealthRuleId,
            targetWord: trimmedCorrect,
            commonMistake: trimmedWrong
        )
        context.insert(boost)
        try? context.save()

        Task {
            await cloudSync.pushStealthBoost(boost)
            statusMessage = cloudSync.lastSyncStatus
        }

        stealthWrong = ""
        stealthCorrect = ""
        statusMessage = "Stealth Boost actief voor volgende sessie!"
    }

    private func refreshYouTubeSentences() async {
        isGeneratingAI = true
        defer { isGeneratingAI = false }
        let ids = channelInput
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        AppConfig.sharedDefaults.set(ids, forKey: AppConfig.SharedKey.youtubeChannelIDs)

        let apiKey = KeychainStore.loadGeminiAPIKey()
        guard !apiKey.isEmpty else {
            statusMessage = "Voer eerst een Gemini API key in."
            return
        }

        do {
            let added = try await YouTubeSentenceService.shared.generateThemedBatch(
                channelIDs: ids,
                apiKey: apiKey,
                context: context
            )
            statusMessage = "\(added) nieuwe geverifieerde YouTube-zinnen toegevoegd!"
        } catch {
            statusMessage = "Generator fout: \(error.localizedDescription)"
        }
    }
}

// MARK: - UICloudSharingController SwiftUI Wrapper

private struct CloudSharingSheet: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UICloudSharingController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            print("[CloudSharingSheet] Failed to save share: \(error)")
        }

        func itemTitle(for csc: UICloudSharingController) -> String? {
            "SpelKracht Gezinssync"
        }
    }
}
