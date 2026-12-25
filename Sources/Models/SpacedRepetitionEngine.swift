import Foundation
import SwiftData

/// Builds Diagnostic, Daily, Focused, and Weekly Test sessions and updates SM-2-lite SRS + RuleMastery.
public enum SpacedRepetitionEngine {

    // MARK: - Session Builders

    /// 18-item onboarding diagnostic: 1 item per rule across Basis, 1ste graad & 2de graad.
    public static func buildDiagnosticSession(context: ModelContext) -> [ExerciseRecord] {
        let all = fetchExercises(context: context).filter { $0.mode != .foutenjacht }
        var picked: [ExerciseRecord] = []
        let byRule = Dictionary(grouping: all, by: \.ruleId)

        for (_, items) in byRule.sorted(by: { $0.key < $1.key }) {
            if let item = items.shuffled().first {
                picked.append(item)
            }
        }
        return picked.shuffled()
    }

    /// Daily drill (~12 items):
    /// - 55% weak rules + active Parent Stealth Boosts + Personal Mistake Bank
    /// - 30% due spaced-repetition reviews
    /// - 15% interleaved mastered curveballs
    /// Always ends with 1 Foutenjacht paragraph if available.
    public static func buildDailySession(context: ModelContext, targetCount: Int = 12) -> [ExerciseRecord] {
        let all = fetchExercises(context: context)
        let masteries = fetchMasteries(context: context)
        let now = Date()

        let regularPool = all.filter { $0.mode != .foutenjacht }
        let foutenjachtPool = all.filter { $0.mode == .foutenjacht }

        // Rank rules by lowest mastery, with Stealth Boost given a strong priority bias.
        let sortedRules = masteries.sorted { lhs, rhs in
            let lhsScore = lhs.masteryScore - (lhs.isStealthBoosted ? 0.35 : 0.0)
            let rhsScore = rhs.masteryScore - (rhs.isStealthBoosted ? 0.35 : 0.0)
            return lhsScore < rhsScore
        }
        let weakRuleIds = Set(sortedRules.prefix(5).map(\.ruleId))

        var selected: [ExerciseRecord] = []
        var usedIds = Set<String>()

        func appendFrom(_ pool: [ExerciseRecord], limit: Int) {
            for item in pool.shuffled() where selected.count < targetCount - 1 {
                guard !usedIds.contains(item.exerciseId) else { continue }
                selected.append(item)
                usedIds.insert(item.exerciseId)
                if selected.count >= limit { break }
            }
        }

        // 1) Weak & Stealth-boosted rules (~6 items)
        let weakPool = regularPool.filter { weakRuleIds.contains($0.ruleId) }
        appendFrom(weakPool, limit: 6)

        // 2) Due spaced-repetition items (~4 items)
        let duePool = regularPool.filter { $0.nextReviewDate <= now }
        appendFrom(duePool, limit: 10)

        // 3) Curveballs / fill remainder (~1 item before Foutenjacht)
        appendFrom(regularPool, limit: targetCount - 1)

        selected.shuffle()

        // 4) Append 1 Foutenjacht paragraph at the end for real proofreading transfer
        if let fj = foutenjachtPool.sorted(by: { $0.nextReviewDate < $1.nextReviewDate }).first {
            selected.append(fj)
        }

        return selected
    }

    /// Weekly Test (Weektoets): 20 mixed items covering all 3 tiers + 2 Foutenjacht paragraphs.
    public static func buildWeeklyTest(context: ModelContext, targetCount: Int = 20) -> [ExerciseRecord] {
        let all = fetchExercises(context: context)
        let regular = all.filter { $0.mode != .foutenjacht }.shuffled()
        let fj = all.filter { $0.mode == .foutenjacht }.shuffled()

        var items = Array(regular.prefix(max(1, targetCount - min(2, fj.count))))
        items.append(contentsOf: fj.prefix(2))
        return items
    }

    /// Targeted rule drill when the user taps a specific rule in SkillMapView.
    public static func buildFocusedSession(ruleId: String, context: ModelContext) -> [ExerciseRecord] {
        let matching = fetchExercises(context: context).filter { $0.ruleId == ruleId }.shuffled()
        return Array(matching.prefix(10))
    }

    // MARK: - Spaced Repetition & Mastery Updates

    public static func recordResult(
        exercise: ExerciseRecord,
        wasCorrectFirstTry: Bool,
        submittedAnswer: String,
        responseTimeMs: Int,
        sessionKind: SessionKind,
        context: ModelContext
    ) {
        // 1. Log attempt
        context.insert(AttemptLog(
            exerciseId: exercise.exerciseId,
            ruleId: exercise.ruleId,
            sessionKind: sessionKind,
            submittedAnswer: submittedAnswer,
            wasCorrectFirstTry: wasCorrectFirstTry,
            responseTimeMs: responseTimeMs
        ))

        // 2. SM-2-lite update on ExerciseRecord
        if wasCorrectFirstTry {
            exercise.repetitions += 1
            switch exercise.repetitions {
            case 1: exercise.intervalDays = 1
            case 2: exercise.intervalDays = 3
            default: exercise.intervalDays = min(30, round(exercise.intervalDays * exercise.easeFactor))
            }
            exercise.easeFactor = min(2.8, exercise.easeFactor + 0.1)
        } else {
            exercise.repetitions = 0
            exercise.intervalDays = 1
            exercise.easeFactor = max(1.3, exercise.easeFactor - 0.25)
        }
        exercise.nextReviewDate = Calendar.current.date(
            byAdding: .day,
            value: Int(exercise.intervalDays),
            to: Date()
        ) ?? Date()

        // 3. Exponential moving average update on RuleMastery
        let targetRuleId = exercise.ruleId
        let descriptor = FetchDescriptor<RuleMastery>(
            predicate: #Predicate { $0.ruleId == targetRuleId }
        )
        if let mastery = try? context.fetch(descriptor).first {
            mastery.totalAttempts += 1
            if wasCorrectFirstTry { mastery.correctAttempts += 1 }
            let alpha = 0.22
            let signal = wasCorrectFirstTry ? 1.0 : 0.0
            mastery.masteryScore = max(0.05, min(1.0, (1.0 - alpha) * mastery.masteryScore + alpha * signal))
            mastery.lastPracticedAt = Date()
        }

        try? context.save()
    }

    /// Converts a user/parent-logged PersonalMistake into a playable ExerciseRecord in SwiftData.
    @discardableResult
    public static func createExercise(from mistake: PersonalMistake, context: ModelContext) -> ExerciseRecord {
        let blanked: String
        if mistake.contextSentence.localizedCaseInsensitiveContains(mistake.correctSpelling) {
            blanked = mistake.contextSentence.replacingOccurrences(
                of: mistake.correctSpelling,
                with: "___",
                options: .caseInsensitive
            )
        } else {
            blanked = "Typ de juiste spelling: ___ (niet: \(mistake.wrongSpelling))"
        }

        let dto = ExerciseDTO(
            id: "personal_\(UUID().uuidString.prefix(8))",
            ruleId: mistake.ruleId,
            mode: .typing,
            promptSentence: blanked,
            spokenSentence: mistake.contextSentence,
            paragraph: nil,
            clue: "Eigen foutenbank (niet: \(mistake.wrongSpelling))",
            options: nil,
            expectedAnswer: mistake.correctSpelling,
            caseSensitive: mistake.correctSpelling.first?.isUppercase == true,
            commonMistake: mistake.wrongSpelling,
            explanation: "Uit je eigen foutenbank: schrijf '\(mistake.correctSpelling)' in plaats van '\(mistake.wrongSpelling)'.",
            topicTag: "Eigen Fout",
            foutenjachtTargets: nil
        )
        let record = ExerciseRecord(from: dto, isAIGenerated: false)
        context.insert(record)
        try? context.save()
        return record
    }

    // MARK: - Helpers

    private static func fetchExercises(context: ModelContext) -> [ExerciseRecord] {
        (try? context.fetch(FetchDescriptor<ExerciseRecord>())) ?? []
    }

    private static func fetchMasteries(context: ModelContext) -> [RuleMastery] {
        (try? context.fetch(FetchDescriptor<RuleMastery>())) ?? []
    }
}
