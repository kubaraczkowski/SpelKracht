import SwiftUI

/// Dedicated Parent Dashboard shown on Dad's iPhone when App Role is set to "Ouder-iPhone".
/// Displays synced 7-day activity, accuracy, earned YouTube time, and per-rule mastery with
/// one-tap Stealth Boost.
struct ParentOverviewView: View {
    @EnvironmentObject private var cloudSync: CloudKitSyncService
    @State private var boostConfirmation: String?

    private var last7Days: [RemoteDailySummary] {
        Array(cloudSync.remoteSummaries.prefix(7))
    }

    private var practicedDaysCount: Int {
        last7Days.filter(\.completedDailyDrill).count
    }

    private var totalMinutesLast7: Int {
        last7Days.reduce(0) { $0 + $1.earnedMinutes }
    }

    private var averageAccuracyLast7: Int {
        let activeDays = last7Days.filter { $0.completedDailyDrill && $0.dailyAccuracy > 0 }
        guard !activeDays.isEmpty else { return 0 }
        let avg = activeDays.reduce(0.0) { $0 + $1.dailyAccuracy } / Double(activeDays.count)
        return Int(round(avg * 100))
    }

    private var groupedRules: [(String, [RemoteRuleMastery])] {
        let grouped = Dictionary(grouping: cloudSync.remoteRuleMasteries, by: \.category)
        return grouped.sorted { $0.key < $1.key }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                connectionCard

                if cloudSync.remoteSummaries.isEmpty && cloudSync.remoteRuleMasteries.isEmpty {
                    setupGuideCard
                } else {
                    kpiGrid
                    dailyHistorySection
                    rulesMasterySection
                }
            }
            .padding()
        }
        .navigationTitle("Ouderoverzicht")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await cloudSync.fetchRemoteParentDashboard() }
                } label: {
                    if cloudSync.isSyncing {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(cloudSync.isSyncing)
            }
        }
        .refreshable {
            await cloudSync.fetchRemoteParentDashboard()
        }
        .task {
            await cloudSync.fetchRemoteParentDashboard()
        }
        .alert("Stealth Boost verzonden", isPresented: Binding(
            get: { boostConfirmation != nil },
            set: { if !$0 { boostConfirmation = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(boostConfirmation ?? "")
        }
    }

    // MARK: - Cards & Sections

    private var connectionCard: some View {
        HStack(spacing: 12) {
            Image(systemName: cloudSync.isLinkedToChildZone ? "icloud.and.arrow.down.fill" : "icloud.slash")
                .font(.title2)
                .foregroundStyle(cloudSync.isLinkedToChildZone ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(cloudSync.isLinkedToChildZone ? "Gekoppeld met kind-iPhone" : "Nog niet gekoppeld")
                    .font(.headline)
                Text(cloudSync.lastSyncStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var setupGuideCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Zo koppel je beide iPhones (eenmalig)", systemImage: "person.2.fill")
                .font(.headline)
                .foregroundStyle(.indigo)

            Text("1. Open op de iPhone van je zoon het tabblad Ouder → CloudKit Ouder ↔ Kind Sync.")
                .font(.subheadline)
            Text("2. Tik daar op 'Deel met Ouder-iPhone' en stuur de iCloud-link naar jouw iPhone (via Berichten of AirDrop).")
                .font(.subheadline)
            Text("3. Tik op jouw iPhone op die link en accepteer de uitnodiging. Trek daarna dit scherm omlaag om te vernieuwen.")
                .font(.subheadline)
            Text("Tip: Laat op de kind-iPhone één keer op 'Sync nu met iCloud' tikken (of een oefening afwerken) zodat de eerste gegevens in iCloud staan.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var kpiGrid: some View {
        HStack(spacing: 12) {
            statTile(
                title: "Dagen (7d)",
                value: "\(practicedDaysCount)/7",
                icon: "calendar.badge.checkmark",
                color: .indigo
            )
            statTile(
                title: "Juist (gem.)",
                value: averageAccuracyLast7 > 0 ? "\(averageAccuracyLast7)%" : "—",
                icon: "target",
                color: averageAccuracyLast7 >= 85 ? .green : .orange
            )
            statTile(
                title: "YouTube (7d)",
                value: "\(totalMinutesLast7)m",
                icon: "play.rectangle.fill",
                color: .red
            )
        }
    }

    private func statTile(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(value)
                .font(.title2.bold().monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var dailyHistorySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Laatste 7 dagen")
                .font(.headline)

            ForEach(last7Days) { day in
                HStack {
                    Image(systemName: day.completedDailyDrill ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(day.completedDailyDrill ? .green : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.dateISO)
                            .font(.subheadline.weight(.semibold))
                        Text(day.completedDailyDrill ? "Drill afgerond · \(Int(round(day.dailyAccuracy * 100)))% eerste poging" : "Nog geen drill afgerond")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(day.earnedMinutes) min")
                        .font(.subheadline.bold())
                        .foregroundStyle(.indigo)
                }
                .padding()
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private var rulesMasterySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Beheersing per regel")
                    .font(.headline)
                Spacer()
                Text("Tik om te boosten")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if groupedRules.isEmpty {
                Text("Zodra de kind-iPhone opnieuw synchroniseert, verschijnen hier alle 18 spellingregels met scores.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            } else {
                ForEach(groupedRules, id: \.0) { category, rules in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(category)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)

                        ForEach(rules) { rule in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(rule.title)
                                        .font(.subheadline.weight(.semibold))
                                    if rule.isStealthBoosted {
                                        Text("BOOST")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(.indigo.opacity(0.25), in: Capsule())
                                            .foregroundStyle(.indigo)
                                    }
                                    Spacer()
                                    Text("\(Int(round(rule.masteryScore * 100)))%")
                                        .font(.caption.bold())
                                        .foregroundStyle(scoreColor(rule.masteryScore))
                                }

                                ProgressView(value: rule.masteryScore)
                                    .tint(scoreColor(rule.masteryScore))

                                HStack {
                                    Text("\(rule.correctAttempts)/\(rule.totalAttempts) juist")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if !rule.isStealthBoosted {
                                        Button("Stealth Boost") {
                                            Task {
                                                await cloudSync.boostRuleFromParent(ruleId: rule.ruleId)
                                                boostConfirmation = "'\(rule.title)' krijgt extra prioriteit in zijn volgende dagelijkse drills."
                                            }
                                        }
                                        .font(.caption.weight(.semibold))
                                        .tint(.indigo)
                                    }
                                }
                            }
                            .padding()
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
            }
        }
    }

    private func scoreColor(_ score: Double) -> Color {
        if score >= 0.8 { return .green }
        if score >= 0.55 { return .orange }
        return .red
    }
}
