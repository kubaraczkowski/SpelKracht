import SwiftUI
import SwiftData
import UIKit
import CloudKit

final class SpelKrachtSceneDelegate: NSObject, UIWindowSceneDelegate {
    /// Handles CloudKit share link when the app is cold-launched from tapping the share link.
    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            Task { @MainActor in
                await CloudKitSyncService.shared.handleAcceptedShare(metadata)
            }
        }
    }

    /// Handles CloudKit share link when the app is already running or suspended.
    func windowScene(
        _ windowScene: UIWindowScene,
        userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata
    ) {
        Task { @MainActor in
            await CloudKitSyncService.shared.handleAcceptedShare(cloudKitShareMetadata)
        }
    }
}

final class SpelKrachtAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SpelKrachtSceneDelegate.self
        return config
    }

    func application(
        _ application: UIApplication,
        userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata
    ) {
        Task { @MainActor in
            await CloudKitSyncService.shared.handleAcceptedShare(cloudKitShareMetadata)
        }
    }
}

@main
struct SpelKrachtApp: App {
    @UIApplicationDelegateAdaptor(SpelKrachtAppDelegate.self) private var appDelegate

    let modelContainer: ModelContainer

    @StateObject private var screenTime = ScreenTimeManager.shared
    @StateObject private var cloudSync = CloudKitSyncService.shared

    init() {
        do {
            let schema = Schema([
                RuleMastery.self,
                ExerciseRecord.self,
                AttemptLog.self,
                PersonalMistake.self,
                DailyRewardState.self,
                StealthBoost.self
            ])
            let config = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .none
            )
            modelContainer = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Could not initialize SwiftData ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(screenTime)
                .environmentObject(cloudSync)
                .preferredColorScheme(.dark)
                .task {
                    SeedLoader.seedIfNeeded(context: modelContainer.mainContext)
                    screenTime.refreshDailyResetIfNeeded()
                    screenTime.refreshAuthorizationStatus()
                    await cloudSync.pullParentUpdates(context: modelContainer.mainContext)
                    await YouTubeSentenceService.shared.autoRefreshIfNeeded(context: modelContainer.mainContext)
                }
        }
        .modelContainer(modelContainer)
    }
}

struct RootTabView: View {
    @AppStorage(AppConfig.SharedKey.appRole, store: AppConfig.sharedDefaults)
    private var appRole: String = "child"

    var body: some View {
        if appRole == "parent" {
            TabView {
                NavigationStack {
                    ParentOverviewView()
                }
                .tabItem {
                    Label("Overzicht", systemImage: "chart.xyaxis.line")
                }

                NavigationStack {
                    ParentPortalView(isStandaloneParentMode: true)
                }
                .tabItem {
                    Label("Instellingen", systemImage: "slider.horizontal.3")
                }
            }
            .tint(.indigo)
        } else {
            TabView {
                NavigationStack {
                    HomeDashboardView()
                }
                .tabItem {
                    Label("Vandaag", systemImage: "bolt.fill")
                }

                NavigationStack {
                    SkillMapView()
                }
                .tabItem {
                    Label("Regels", systemImage: "chart.bar.fill")
                }

                NavigationStack {
                    ParentPortalView(isStandaloneParentMode: false)
                }
                .tabItem {
                    Label("Ouder", systemImage: "lock.shield.fill")
                }
            }
            .tint(.indigo)
        }
    }
}
