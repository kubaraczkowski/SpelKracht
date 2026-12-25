import SwiftUI
import SwiftData

struct HomeDashboardView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var screenTime: ScreenTimeManager

    @Query(sort: \RuleMastery.masteryScore) private var masteries: [RuleMastery]
    @Query private var attempts: [AttemptLog]

    @State private var activeSession: ActiveSession?

    struct ActiveSession: Identifiable {
        let id = UUID()
        let kind: SessionKind
        let exercises: [ExerciseRecord]
    }

    private var needsDiagnostic: Bool {
        attempts.isEmpty
    }

    private var topWeakRules: [RuleMastery] {
        Array(masteries.prefix(3))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                youtubeRewardCard

                if needsDiagnostic {
                    actionBanner(
                        title: "Start Instaptoets (5 min)",
                        subtitle: "Ontdek meteen welke regels al top zijn en waar je snel punten wint.",
                        icon: "sparkles",
                        color: .orange
                    ) {
                        let items = SpacedRepetitionEngine.buildDiagnosticSession(context: context)
                        activeSession = ActiveSession(kind: .diagnostic, exercises: items)
                    }
                } else {
                    actionBanner(
                        title: "Dagelijkse Drill (12 vragen)",
                        subtitle: "Haal ≥ 85% voor +10 min YouTube (afwerken = +5 min).",
                        icon: "bolt.fill",
                        color: .indigo
                    ) {
                        let items = SpacedRepetitionEngine.buildDailySession(context: context)
                        activeSession = ActiveSession(kind: .daily, exercises: items)
                    }

                    actionBanner(
                        title: "Weektoets (20 vragen)",
                        subtitle: "Alle regels door elkaar · ≥ 80% geeft +20 min bonus!",
                        icon: "trophy.fill",
                        color: .teal
                    ) {
                        let items = SpacedRepetitionEngine.buildWeeklyTest(context: context)
                        activeSession = ActiveSession(kind: .weeklyTest, exercises: items)
                    }
                }

                if !topWeakRules.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Focusregels van deze week")
                            .font(.headline)

                        ForEach(topWeakRules) { rule in
                            Button {
                                let items = SpacedRepetitionEngine.buildFocusedSession(ruleId: rule.ruleId, context: context)
                                activeSession = ActiveSession(kind: .focusedRule, exercises: items)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(rule.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text(rule.category)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("\(Int(rule.masteryScore * 100))%")
                                        .font(.subheadline.bold())
                                        .foregroundStyle(rule.masteryScore < 0.6 ? .orange : .green)
                                }
                                .padding()
                                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("SpelKracht")
        .fullScreenCover(item: $activeSession) { session in
            NavigationStack {
                DrillSessionView(sessionKind: session.kind, exercises: session.exercises)
            }
        }
    }

    private var youtubeRewardCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("YouTube-tijd vandaag", systemImage: "play.rectangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.red)
                Spacer()
                Text(screenTime.isYouTubeShielded ? "Vergrendeld" : "Ontgrendeld")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background((screenTime.isYouTubeShielded ? Color.red : Color.green).opacity(0.2), in: Capsule())
                    .foregroundStyle(screenTime.isYouTubeShielded ? .red : .green)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(screenTime.earnedMinutesToday)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                Text("minuten verdiend")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Text("Basisbudget = 0 min · Reset elke nacht om 00:00")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color.indigo.opacity(0.28), Color(.secondarySystemBackground)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 18)
        )
    }

    private func actionBanner(
        title: String,
        subtitle: String,
        icon: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title2)
                    .frame(width: 46, height: 46)
                    .background(color.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(color)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}
