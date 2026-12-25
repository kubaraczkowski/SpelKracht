import SwiftUI
import SwiftData
import UIKit

/// Runs a full Diagnostic, Daily Drill, Focused Rule, or Weekly Test session,
/// including the mandatory Revenge Round (Herkansing) for any missed items.
struct DrillSessionView: View {
    let sessionKind: SessionKind
    let exercises: [ExerciseRecord]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var screenTime: ScreenTimeManager
    @EnvironmentObject private var cloudSync: CloudKitSyncService

    @State private var currentIndex = 0
    @State private var firstTryCorrectCount = 0
    @State private var revengeQueue: [ExerciseRecord] = []
    @State private var isInRevengeRound = false
    @State private var itemStartedAt = Date()

    @State private var feedbackState: FeedbackBanner?
    @State private var sessionFinished = false
    @State private var unlockedMinutesThisSession = 0

    struct FeedbackBanner {
        let isCorrect: Bool
        let expected: String
        let explanation: String
    }

    private var activeQueue: [ExerciseRecord] {
        isInRevengeRound ? revengeQueue : exercises
    }

    private var currentExercise: ExerciseRecord? {
        guard currentIndex < activeQueue.count else { return nil }
        return activeQueue[currentIndex]
    }

    private var accuracy: Double {
        guard !exercises.isEmpty else { return 0 }
        return Double(firstTryCorrectCount) / Double(exercises.count)
    }

    var body: some View {
        VStack(spacing: 16) {
            if sessionFinished {
                summaryView
            } else if let exercise = currentExercise {
                progressHeader

                ScrollView {
                    VStack(spacing: 20) {
                        drillContent(for: exercise)

                        if let banner = feedbackState {
                            feedbackCard(banner)
                        }
                    }
                    .padding()
                }
            } else {
                ContentUnavailableView("Geen oefeningen gevonden", systemImage: "tray")
            }
        }
        .navigationTitle(isInRevengeRound ? "Herkansing" : sessionKind.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            itemStartedAt = Date()
        }
    }

    // MARK: - Subviews

    private var progressHeader: some View {
        VStack(spacing: 6) {
            ProgressView(value: Double(currentIndex), total: Double(max(1, activeQueue.count)))
                .tint(isInRevengeRound ? .orange : .indigo)
            HStack {
                Text(isInRevengeRound ? "Herkansing: \(currentIndex + 1)/\(activeQueue.count)" : "Vraag \(currentIndex + 1) van \(activeQueue.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !isInRevengeRound && sessionKind != .weeklyTest {
                    Text("\(Int(accuracy * 100))% juist")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.indigo)
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    @ViewBuilder
    private func drillContent(for exercise: ExerciseRecord) -> some View {
        switch exercise.mode {
        case .typing:
            TypingDrillView(exercise: exercise, isLocked: feedbackState != nil) { submitted in
                evaluate(submitted: submitted, for: exercise)
            }
        case .quickReflex:
            QuickReflexView(exercise: exercise, isLocked: feedbackState != nil) { chosen in
                evaluate(submitted: chosen, for: exercise)
            }
        case .miniDictee:
            MiniDicteeView(exercise: exercise, isLocked: feedbackState != nil) { submitted in
                evaluate(submitted: submitted, for: exercise)
            }
        case .foutenjacht:
            FoutenjachtView(exercise: exercise) { perfect, summary in
                let ms = Int(Date().timeIntervalSince(itemStartedAt) * 1000)
                if !isInRevengeRound {
                    if perfect { firstTryCorrectCount += 1 }
                    SpacedRepetitionEngine.recordResult(
                        exercise: exercise,
                        wasCorrectFirstTry: perfect,
                        submittedAnswer: summary,
                        responseTimeMs: ms,
                        sessionKind: sessionKind,
                        context: context
                    )
                }
                feedbackState = FeedbackBanner(
                    isCorrect: perfect,
                    expected: "Alle fouten verbeterd",
                    explanation: exercise.explanation
                )
            }
        }
    }

    private func feedbackCard(_ banner: FeedbackBanner) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: banner.isCorrect ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(banner.isCorrect ? .green : .red)
                Text(banner.isCorrect ? "Juist!" : "Juiste vorm: \(banner.expected)")
                    .font(.headline)
                    .foregroundStyle(banner.isCorrect ? .green : .red)
            }

            if sessionKind != .weeklyTest || isInRevengeRound {
                Text(banner.explanation)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
            }

            Button(action: advance) {
                Text("Volgende")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(banner.isCorrect ? .green : .orange)
        }
        .padding()
        .background((banner.isCorrect ? Color.green : Color.red).opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
    }

    private var summaryView: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: accuracy >= 0.85 ? "flame.fill" : "checkmark.seal.fill")
                .font(.system(size: 64))
                .foregroundStyle(accuracy >= 0.85 ? .orange : .indigo)

            Text("\(sessionKind.rawValue) klaar!")
                .font(.largeTitle.bold())

            Text("Score (eerste poging): \(firstTryCorrectCount)/\(exercises.count) (\(Int(accuracy * 100))%)")
                .font(.title3.weight(.semibold))

            if unlockedMinutesThisSession > 0 {
                VStack(spacing: 6) {
                    Text("+\(unlockedMinutesThisSession) min YouTube vrijgespeeld!")
                        .font(.headline)
                        .foregroundStyle(.green)
                    Text("Vandaag totaal beschikbaar: \(screenTime.earnedMinutesToday) min")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 16))
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Text("Terug naar overzicht")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(.indigo)
        }
        .padding()
    }

    // MARK: - Evaluation & Flow

    private func evaluate(submitted: String, for exercise: ExerciseRecord) {
        let elapsedMs = Int(Date().timeIntervalSince(itemStartedAt) * 1000)
        // Anti-speed-click guard
        guard elapsedMs >= 350 else { return }

        let correct = SpellingJudge.isCorrect(
            submitted: submitted,
            expected: exercise.expectedAnswer,
            caseSensitive: exercise.caseSensitive
        )

        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(correct ? .success : .error)

        if !isInRevengeRound {
            if correct {
                firstTryCorrectCount += 1
            } else if sessionKind != .diagnostic {
                revengeQueue.append(exercise)
            }
            SpacedRepetitionEngine.recordResult(
                exercise: exercise,
                wasCorrectFirstTry: correct,
                submittedAnswer: submitted,
                responseTimeMs: elapsedMs,
                sessionKind: sessionKind,
                context: context
            )
        } else if !correct {
            // Must get it right to clear Revenge Round
            revengeQueue.append(exercise)
        }

        feedbackState = FeedbackBanner(
            isCorrect: correct,
            expected: exercise.expectedAnswer,
            explanation: exercise.explanation
        )
    }

    private func advance() {
        feedbackState = nil
        itemStartedAt = Date()

        if currentIndex + 1 < activeQueue.count {
            currentIndex += 1
        } else if !isInRevengeRound && !revengeQueue.isEmpty {
            isInRevengeRound = true
            currentIndex = 0
        } else {
            completeSession()
        }
    }

    private func completeSession() {
        let defaults = AppConfig.sharedDefaults
        let completionBonus = defaults.object(forKey: AppConfig.SharedKey.completionBonusMinutes) as? Int
            ?? AppConfig.defaultDailyCompletionMinutes
        let highAccBonus = defaults.object(forKey: AppConfig.SharedKey.highAccuracyBonusMinutes) as? Int
            ?? AppConfig.defaultDailyHighAccuracyMinutes
        let highAccThreshold = defaults.object(forKey: AppConfig.SharedKey.highAccuracyThreshold) as? Double
            ?? AppConfig.defaultHighAccuracyThreshold
        let weeklyBonus = defaults.object(forKey: AppConfig.SharedKey.weeklyBonusMinutes) as? Int
            ?? AppConfig.defaultWeeklyTestBonusMinutes

        var deltaMinutes = 0
        switch sessionKind {
        case .daily:
            let earned = accuracy >= highAccThreshold ? highAccBonus : completionBonus
            deltaMinutes = screenTime.grantDailyDrillReward(minutes: earned)
        case .weeklyTest:
            if accuracy >= AppConfig.defaultWeeklyTestPassThreshold {
                deltaMinutes = screenTime.addBonusMinutes(weeklyBonus)
            }
        case .diagnostic:
            deltaMinutes = screenTime.addBonusMinutes(completionBonus)
        case .focusedRule:
            deltaMinutes = 0
        }

        unlockedMinutesThisSession = deltaMinutes
        persistDailyRewardState(deltaMinutes: deltaMinutes)
        sessionFinished = true

        Task {
            await cloudSync.pushDailySummary(context: context)
            await YouTubeSentenceService.shared.autoRefreshIfNeeded(context: context)
        }
    }

    private func persistDailyRewardState(deltaMinutes: Int) {
        let today = AppConfig.todayISO
        let descriptor = FetchDescriptor<DailyRewardState>(predicate: #Predicate { $0.dateISO == today })
        let state = (try? context.fetch(descriptor).first) ?? {
            let created = DailyRewardState(dateISO: today)
            context.insert(created)
            return created
        }()

        if sessionKind == .daily {
            state.completedDailyDrill = true
            state.dailyFirstTryAccuracy = max(state.dailyFirstTryAccuracy, accuracy)
        } else if sessionKind == .weeklyTest {
            state.completedWeeklyTest = true
            state.weeklyTestAccuracy = max(state.weeklyTestAccuracy, accuracy)
            if accuracy >= AppConfig.defaultWeeklyTestPassThreshold {
                state.streakFreezesAvailable += 1
            }
        }
        state.earnedYouTubeMinutes = screenTime.earnedMinutesToday
        try? context.save()
    }
}
