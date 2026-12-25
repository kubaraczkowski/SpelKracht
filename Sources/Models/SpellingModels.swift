import Foundation
import SwiftData

// MARK: - Drill Modes

public enum DrillMode: String, Codable, CaseIterable, Sendable {
    case typing = "typing"
    case quickReflex = "quick_reflex"
    case miniDictee = "mini_dictee"
    case foutenjacht = "foutenjacht"

    public var displayTitle: String {
        switch self {
        case .typing: return "Invuloefening"
        case .quickReflex: return "Snelle Reflex"
        case .miniDictee: return "Mini-dictee"
        case .foutenjacht: return "Foutenjacht"
        }
    }

    public var systemImage: String {
        switch self {
        case .typing: return "keyboard"
        case .quickReflex: return "bolt.circle.fill"
        case .miniDictee: return "speaker.wave.2.fill"
        case .foutenjacht: return "magnifyingglass"
        }
    }
}

public enum SessionKind: String, Sendable {
    case diagnostic = "Instaptoets"
    case daily = "Dagelijkse Drill"
    case weeklyTest = "Weektoets"
    case focusedRule = "Regeltraining"
}

// MARK: - JSON Seed DTOs

public struct SpellingRuleDTO: Codable, Identifiable, Sendable {
    public let id: String
    public let category: String
    public let title: String
    public let tier: Int
    public let shortRule: String
    public let examples: [String]
}

public struct FoutenjachtTargetDTO: Codable, Identifiable, Hashable, Sendable {
    public var id: String { "\(wrongToken)->\(correctToken)" }
    public let wrongToken: String
    public let correctToken: String
    public let ruleId: String
    public let explanation: String
}

public struct ExerciseSeedFileDTO: Codable, Sendable {
    public let version: Int
    public let locale: String
    public let exercises: [ExerciseDTO]
}

public struct ExerciseDTO: Codable, Identifiable, Sendable {
    public let id: String
    public let ruleId: String
    public let mode: DrillMode
    public let promptSentence: String
    public let spokenSentence: String?
    public let paragraph: String?
    public let clue: String?
    public let options: [String]?
    public let expectedAnswer: String
    public let caseSensitive: Bool
    public let commonMistake: String?
    public let explanation: String
    public let topicTag: String?
    public let foutenjachtTargets: [FoutenjachtTargetDTO]?
}

// MARK: - SwiftData Persistent Models

@Model
public final class RuleMastery {
    @Attribute(.unique) public var ruleId: String
    public var category: String
    public var title: String
    public var tier: Int
    public var shortRule: String
    public var masteryScore: Double // 0.0 ... 1.0
    public var totalAttempts: Int
    public var correctAttempts: Int
    public var isStealthBoosted: Bool
    public var lastPracticedAt: Date?

    public init(
        ruleId: String,
        category: String,
        title: String,
        tier: Int,
        shortRule: String,
        masteryScore: Double = 0.45,
        totalAttempts: Int = 0,
        correctAttempts: Int = 0,
        isStealthBoosted: Bool = false,
        lastPracticedAt: Date? = nil
    ) {
        self.ruleId = ruleId
        self.category = category
        self.title = title
        self.tier = tier
        self.shortRule = shortRule
        self.masteryScore = masteryScore
        self.totalAttempts = totalAttempts
        self.correctAttempts = correctAttempts
        self.isStealthBoosted = isStealthBoosted
        self.lastPracticedAt = lastPracticedAt
    }
}

@Model
public final class ExerciseRecord {
    @Attribute(.unique) public var exerciseId: String
    public var ruleId: String
    public var modeRaw: String
    public var promptSentence: String
    public var spokenSentence: String?
    public var paragraph: String?
    public var clue: String?
    public var optionsJSON: String?
    public var expectedAnswer: String
    public var caseSensitive: Bool
    public var commonMistake: String?
    public var explanation: String
    public var topicTag: String
    public var foutenjachtJSON: String?
    public var isAIGenerated: Bool

    // SM-2-lite spaced repetition fields
    public var intervalDays: Double
    public var easeFactor: Double
    public var repetitions: Int
    public var nextReviewDate: Date

    public init(from dto: ExerciseDTO, isAIGenerated: Bool = false) {
        self.exerciseId = dto.id
        self.ruleId = dto.ruleId
        self.modeRaw = dto.mode.rawValue
        self.promptSentence = dto.promptSentence
        self.spokenSentence = dto.spokenSentence
        self.paragraph = dto.paragraph
        self.clue = dto.clue
        if let options = dto.options, let data = try? JSONEncoder().encode(options) {
            self.optionsJSON = String(data: data, encoding: .utf8)
        }
        self.expectedAnswer = dto.expectedAnswer
        self.caseSensitive = dto.caseSensitive
        self.commonMistake = dto.commonMistake
        self.explanation = dto.explanation
        self.topicTag = dto.topicTag ?? "Algemeen"
        if let targets = dto.foutenjachtTargets, let data = try? JSONEncoder().encode(targets) {
            self.foutenjachtJSON = String(data: data, encoding: .utf8)
        }
        self.isAIGenerated = isAIGenerated
        self.intervalDays = 1.0
        self.easeFactor = 2.5
        self.repetitions = 0
        self.nextReviewDate = Date()
    }

    public var mode: DrillMode {
        DrillMode(rawValue: modeRaw) ?? .typing
    }

    public var options: [String] {
        guard let json = optionsJSON, let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    public var foutenjachtTargets: [FoutenjachtTargetDTO] {
        guard let json = foutenjachtJSON, let data = json.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([FoutenjachtTargetDTO].self, from: data)) ?? []
    }
}

@Model
public final class AttemptLog {
    public var timestamp: Date
    public var exerciseId: String
    public var ruleId: String
    public var sessionKindRaw: String
    public var submittedAnswer: String
    public var wasCorrectFirstTry: Bool
    public var responseTimeMs: Int

    public init(
        exerciseId: String,
        ruleId: String,
        sessionKind: SessionKind,
        submittedAnswer: String,
        wasCorrectFirstTry: Bool,
        responseTimeMs: Int
    ) {
        self.timestamp = Date()
        self.exerciseId = exerciseId
        self.ruleId = ruleId
        self.sessionKindRaw = sessionKind.rawValue
        self.submittedAnswer = submittedAnswer
        self.wasCorrectFirstTry = wasCorrectFirstTry
        self.responseTimeMs = responseTimeMs
    }
}

@Model
public final class PersonalMistake {
    public var createdAt: Date
    public var wrongSpelling: String
    public var correctSpelling: String
    public var contextSentence: String
    public var ruleId: String
    public var addedByParent: Bool
    public var masteredCount: Int

    public init(
        wrongSpelling: String,
        correctSpelling: String,
        contextSentence: String,
        ruleId: String,
        addedByParent: Bool = false
    ) {
        self.createdAt = Date()
        self.wrongSpelling = wrongSpelling
        self.correctSpelling = correctSpelling
        self.contextSentence = contextSentence
        self.ruleId = ruleId
        self.addedByParent = addedByParent
        self.masteredCount = 0
    }
}

@Model
public final class DailyRewardState {
    @Attribute(.unique) public var dateISO: String
    public var completedDailyDrill: Bool
    public var dailyFirstTryAccuracy: Double
    public var completedWeeklyTest: Bool
    public var weeklyTestAccuracy: Double
    public var earnedYouTubeMinutes: Int
    public var currentStreakDays: Int
    public var streakFreezesAvailable: Int

    public init(
        dateISO: String = AppConfig.todayISO,
        completedDailyDrill: Bool = false,
        dailyFirstTryAccuracy: Double = 0,
        completedWeeklyTest: Bool = false,
        weeklyTestAccuracy: Double = 0,
        earnedYouTubeMinutes: Int = 0,
        currentStreakDays: Int = 0,
        streakFreezesAvailable: Int = 1
    ) {
        self.dateISO = dateISO
        self.completedDailyDrill = completedDailyDrill
        self.dailyFirstTryAccuracy = dailyFirstTryAccuracy
        self.completedWeeklyTest = completedWeeklyTest
        self.weeklyTestAccuracy = weeklyTestAccuracy
        self.earnedYouTubeMinutes = earnedYouTubeMinutes
        self.currentStreakDays = currentStreakDays
        self.streakFreezesAvailable = streakFreezesAvailable
    }
}

@Model
public final class StealthBoost {
    @Attribute(.unique) public var boostId: String
    public var ruleId: String?
    public var targetWord: String?
    public var commonMistake: String?
    public var active: Bool
    public var createdAt: Date

    public init(
        boostId: String = UUID().uuidString,
        ruleId: String? = nil,
        targetWord: String? = nil,
        commonMistake: String? = nil,
        active: Bool = true
    ) {
        self.boostId = boostId
        self.ruleId = ruleId
        self.targetWord = targetWord
        self.commonMistake = commonMistake
        self.active = active
        self.createdAt = Date()
    }
}

// MARK: - Spelling Verification Helper

public enum SpellingJudge {
    /// Normalizes curly apostrophes/whitespace so iOS punctuation quirks don't cause false negatives,
    /// while strictly enforcing Dutch diacritics (ë, ï, ü, é) and optional case sensitivity.
    public static func normalize(_ raw: String) -> String {
        raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .precomposedStringWithCanonicalMapping
    }

    public static func isCorrect(submitted: String, expected: String, caseSensitive: Bool) -> Bool {
        let lhs = normalize(submitted)
        let rhs = normalize(expected)
        if caseSensitive {
            return lhs == rhs
        }
        return lhs.localizedLowercase == rhs.localizedLowercase
    }
}

// MARK: - Bundle Seed Loader

public enum SeedLoader {
    public static func seedIfNeeded(context: ModelContext) {
        let existingRules = (try? context.fetch(FetchDescriptor<RuleMastery>())) ?? []
        if existingRules.isEmpty,
           let url = Bundle.main.url(forResource: "spelling_rules", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let rules = try? JSONDecoder().decode([SpellingRuleDTO].self, from: data) {
            for rule in rules {
                context.insert(RuleMastery(
                    ruleId: rule.id,
                    category: rule.category,
                    title: rule.title,
                    tier: rule.tier,
                    shortRule: rule.shortRule
                ))
            }
        }

        let existingExercises = (try? context.fetch(FetchDescriptor<ExerciseRecord>())) ?? []
        if let url = Bundle.main.url(forResource: "seed_exercises", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let seedFile = try? JSONDecoder().decode(ExerciseSeedFileDTO.self, from: data) {
            let existingById = Dictionary(uniqueKeysWithValues: existingExercises.map { ($0.exerciseId, $0) })
            for dto in seedFile.exercises {
                if let existing = existingById[dto.id] {
                    // Refresh improved clues/wording on app updates without losing SRS progress
                    existing.clue = dto.clue
                    existing.promptSentence = dto.promptSentence
                    existing.explanation = dto.explanation
                } else {
                    context.insert(ExerciseRecord(from: dto))
                }
            }
        }

        try? context.save()
    }
}
