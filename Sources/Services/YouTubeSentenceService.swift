import Foundation
import SwiftData

/// Hybrid Pipeline:
/// 1. Fetches recent video titles from public YouTube RSS feeds (free, supports `UC...` IDs and `@handles`).
/// 2. Selects verified target words from the student's weakest Dutch rules—preferring words he has
///    already seen that have the fewest sentence variants, so spaced repetition uses fresh contexts!
/// 3. Calls Gemini REST API (`gemini-2.5-flash`) with structured JSON output to wrap those EXACT
///    verified target words in fun Belgian-Dutch (`nl-BE`) sentences about his favorite channels.
/// 4. Deterministically validates every item (single `___`, no answer leakage, non-duplicate sentence)
///    before persisting to SwiftData so the LLM can never introduce wrong Dutch spelling answers.
final class YouTubeSentenceService: Sendable {
    static let shared = YouTubeSentenceService()
    private init() {}

    private static let maxStoredAIExercises = 300
    private static let minUnseenWeakExercisesBeforeTopUp = 15
    private static let minAutoRefreshIntervalSeconds: TimeInterval = 2 * 3600 // 2-hour safety throttle

    struct VerifiedTarget: Codable {
        let ruleId: String
        let targetWord: String
        let clue: String
        let commonMistake: String
        let caseSensitive: Bool
        let explanation: String
    }

    struct GeneratedItem: Codable {
        let ruleId: String
        let targetWord: String
        let promptSentence: String
        let topicTag: String
    }

    // MARK: - Public Batch Runner

    /// Quietly generates fresh YouTube + Gemini exercises in the background whenever:
    /// 1) Unseen exercises for the student's weakest/boosted rules drop below 15 (e.g., after working
    ///    through the built-in bank, so repeated target words get brand-new context sentences), OR
    /// 2) It has been at least 3 days since the last batch.
    @MainActor
    func autoRefreshIfNeeded(context: ModelContext) async {
        let role = AppConfig.sharedDefaults.string(forKey: AppConfig.SharedKey.appRole) ?? "child"
        guard role == "child" else { return }

        let apiKey = KeychainStore.loadGeminiAPIKey()
        guard !apiKey.isEmpty else { return }

        let now = Date()
        let lastTS = AppConfig.sharedDefaults.double(forKey: AppConfig.SharedKey.lastGeminiSyncTimestamp)
        if lastTS > 0, now.timeIntervalSince1970 - lastTS < Self.minAutoRefreshIntervalSeconds {
            return
        }

        let needsLowFreshnessTopUp = unseenWeakExerciseCount(context: context) < Self.minUnseenWeakExercisesBeforeTopUp
        let isStaleByDays: Bool = {
            guard let lastISO = AppConfig.sharedDefaults.string(forKey: AppConfig.SharedKey.lastGeminiSyncISO),
                  let lastDate = Self.parseISO(lastISO),
                  let days = Calendar.current.dateComponents([.day], from: lastDate, to: now).day else {
                return true
            }
            return days >= 3
        }()

        guard needsLowFreshnessTopUp || isStaleByDays else { return }

        let channels = AppConfig.sharedDefaults.stringArray(forKey: AppConfig.SharedKey.youtubeChannelIDs)
            ?? AppConfig.defaultYouTubeChannelIDs
        let validChannels = channels.isEmpty ? AppConfig.defaultYouTubeChannelIDs : channels

        _ = try? await generateThemedBatch(
            channelIDs: validChannels,
            apiKey: apiKey,
            context: context,
            batchSize: 12
        )
    }

    private static func parseISO(_ iso: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: iso)
    }

    @MainActor
    private func unseenWeakExerciseCount(context: ModelContext) -> Int {
        let masteries = ((try? context.fetch(FetchDescriptor<RuleMastery>())) ?? [])
            .sorted { ($0.masteryScore - ($0.isStealthBoosted ? 0.35 : 0)) < ($1.masteryScore - ($1.isStealthBoosted ? 0.35 : 0)) }
        let weakRules = Set(masteries.prefix(6).map(\.ruleId))

        let attemptedIds = Set(((try? context.fetch(FetchDescriptor<AttemptLog>())) ?? []).map(\.exerciseId))
        let allExercises = (try? context.fetch(FetchDescriptor<ExerciseRecord>())) ?? []

        return allExercises.filter {
            $0.mode != .foutenjacht &&
            weakRules.contains($0.ruleId) &&
            !attemptedIds.contains($0.exerciseId)
        }.count
    }

    @MainActor
    func generateThemedBatch(
        channelIDs: [String],
        apiKey: String,
        context: ModelContext,
        batchSize: Int = 12
    ) async throws -> Int {
        let titles = await fetchRecentTitles(channelIDs: channelIDs)
        let targets = pickVerifiedTargets(context: context, limit: batchSize)
        guard !targets.isEmpty else { return 0 }

        let existingExercises = (try? context.fetch(FetchDescriptor<ExerciseRecord>())) ?? []
        var existingSentences = Set(
            existingExercises.map { SpellingJudge.normalize($0.promptSentence).localizedLowercase }
        )

        let generated = try await requestGeminiSentences(
            titles: titles.isEmpty
                ? [
                    "MrBeast 100 uur overleven",
                    "SAMTIME iPhone vs Android parodie",
                    "Mrwhosetheboss & MKBHD nieuwste smartphone review",
                    "Timon Verbeeck Vlaamse challenge",
                    "Real Madrid Champions League hoogtepunten",
                    "SpaceX Starship lancering en landing"
                ]
                : titles,
            targets: targets,
            apiKey: apiKey
        )

        var insertedCount = 0
        for item in generated {
            guard let matchedTarget = targets.first(where: {
                $0.ruleId == item.ruleId &&
                SpellingJudge.isCorrect(submitted: item.targetWord, expected: $0.targetWord, caseSensitive: $0.caseSensitive)
            }) else {
                continue
            }

            // Deterministic safety checks:
            // 1) Must contain exactly one blank "___"
            let blankCount = item.promptSentence.components(separatedBy: "___").count - 1
            guard blankCount == 1 else { continue }
            // 2) Must not accidentally leak the answer inside the sentence
            if matchedTarget.targetWord.count >= 4 &&
                item.promptSentence.localizedCaseInsensitiveContains(matchedTarget.targetWord) {
                continue
            }
            // 3) Must be a genuinely new sentence (no duplicate context!)
            let normPrompt = SpellingJudge.normalize(item.promptSentence).localizedLowercase
            guard !existingSentences.contains(normPrompt) else { continue }
            existingSentences.insert(normPrompt)

            let dto = ExerciseDTO(
                id: "ai_\(UUID().uuidString.prefix(10))",
                ruleId: matchedTarget.ruleId,
                mode: .typing,
                promptSentence: item.promptSentence,
                spokenSentence: item.promptSentence.replacingOccurrences(of: "___", with: matchedTarget.targetWord),
                paragraph: nil,
                clue: matchedTarget.clue,
                options: nil,
                expectedAnswer: matchedTarget.targetWord,
                caseSensitive: matchedTarget.caseSensitive,
                commonMistake: matchedTarget.commonMistake,
                explanation: matchedTarget.explanation,
                topicTag: item.topicTag,
                foutenjachtTargets: nil
            )
            context.insert(ExerciseRecord(from: dto, isAIGenerated: true))
            insertedCount += 1
        }

        pruneOldAIExercisesIfNeeded(context: context)
        try? context.save()
        AppConfig.sharedDefaults.set(AppConfig.todayISO, forKey: AppConfig.SharedKey.lastGeminiSyncISO)
        AppConfig.sharedDefaults.set(Date().timeIntervalSince1970, forKey: AppConfig.SharedKey.lastGeminiSyncTimestamp)
        return insertedCount
    }

    @MainActor
    private func pruneOldAIExercisesIfNeeded(context: ModelContext) {
        let aiExercises = ((try? context.fetch(FetchDescriptor<ExerciseRecord>())) ?? [])
            .filter(\.isAIGenerated)
        guard aiExercises.count > Self.maxStoredAIExercises else { return }

        // Remove the most-mastered AI exercises first (highest repetitions / farthest review date)
        let overflow = aiExercises.count - Self.maxStoredAIExercises
        let candidates = aiExercises.sorted {
            if $0.repetitions != $1.repetitions { return $0.repetitions > $1.repetitions }
            return $0.nextReviewDate > $1.nextReviewDate
        }
        for old in candidates.prefix(overflow) {
            context.delete(old)
        }
    }

    // MARK: - Step 1: Free YouTube RSS Feed Parser (supports UC... IDs & @handles)

    private func fetchRecentTitles(channelIDs: [String]) async -> [String] {
        var allTitles: [String] = []
        // Shuffle so every batch pulls a fresh mix across all configured channels
        for rawEntry in channelIDs.shuffled().prefix(12) {
            guard let resolvedID = await resolveChannelID(rawEntry),
                  let url = URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(resolvedID)") else {
                continue
            }
            if let (data, _) = try? await URLSession.shared.data(from: url) {
                let parser = YouTubeRSSTitleParser()
                let parsed = parser.parse(data: data)
                allTitles.append(contentsOf: parsed.prefix(3))
            }
        }
        return allTitles
    }

    /// Resolves either a direct `UC...` channel ID or a YouTube `@handle` (cached in App Group defaults).
    private func resolveChannelID(_ rawEntry: String) async -> String? {
        let trimmed = rawEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("UC") && trimmed.count >= 20 && !trimmed.contains("/") {
            return trimmed
        }

        let handleKey = trimmed.hasPrefix("@") ? trimmed : "@\(trimmed)"
        var cache = AppConfig.sharedDefaults.dictionary(forKey: AppConfig.SharedKey.resolvedYouTubeHandles) as? [String: String] ?? [:]
        if let cached = cache[handleKey], cached.hasPrefix("UC") {
            return cached
        }

        guard let encoded = handleKey.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://www.youtube.com/\(encoded)") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.setValue("SOCS=CAI; CONSENT=YES+cb", forHTTPHeaderField: "Cookie")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let html = String(data: data, encoding: .utf8) else {
            return nil
        }

        let patterns = [
            "\"externalId\":\"(UC[A-Za-z0-9_-]{22})\"",
            "\"channelId\":\"(UC[A-Za-z0-9_-]{22})\"",
            "youtube\\.com/channel/(UC[A-Za-z0-9_-]{22})"
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let range = Range(match.range(at: 1), in: html) {
                let channelID = String(html[range])
                cache[handleKey] = channelID
                AppConfig.sharedDefaults.set(cache, forKey: AppConfig.SharedKey.resolvedYouTubeHandles)
                return channelID
            }
        }
        return nil
    }

    // MARK: - Step 2: Select Verified Targets (preferring practiced weak words needing fresh contexts)

    @MainActor
    private func pickVerifiedTargets(context: ModelContext, limit: Int) -> [VerifiedTarget] {
        let masteries = ((try? context.fetch(FetchDescriptor<RuleMastery>())) ?? [])
            .sorted { ($0.masteryScore - ($0.isStealthBoosted ? 0.35 : 0)) < ($1.masteryScore - ($1.isStealthBoosted ? 0.35 : 0)) }
        let weakRules = Set(masteries.prefix(8).map(\.ruleId))

        let allExercises = (try? context.fetch(FetchDescriptor<ExerciseRecord>())) ?? []
        let attemptedIds = Set(((try? context.fetch(FetchDescriptor<AttemptLog>())) ?? []).map(\.exerciseId))

        // Count how many sentence variants each verified word already has
        var variantCountByWord: [String: Int] = [:]
        var seenWordsByStudent = Set<String>()
        for ex in allExercises where ex.mode != .foutenjacht {
            let norm = SpellingJudge.normalize(ex.expectedAnswer).localizedLowercase
            variantCountByWord[norm, default: 0] += 1
            if attemptedIds.contains(ex.exerciseId) {
                seenWordsByStudent.insert(norm)
            }
        }

        // Pull from weak rules first (with fallback to all rules), prioritizing words the student
        // has already seen that have the fewest sentence variants so repetitions get fresh contexts!
        let seedPool = allExercises
            .filter { !$0.isAIGenerated && $0.mode != .foutenjacht }
            .shuffled()

        let prioritized = seedPool.sorted { lhs, rhs in
            let lhsWeak = weakRules.contains(lhs.ruleId)
            let rhsWeak = weakRules.contains(rhs.ruleId)
            if lhsWeak != rhsWeak { return lhsWeak }

            let lhsNorm = SpellingJudge.normalize(lhs.expectedAnswer).localizedLowercase
            let rhsNorm = SpellingJudge.normalize(rhs.expectedAnswer).localizedLowercase

            let lhsVariants = variantCountByWord[lhsNorm, default: 1]
            let rhsVariants = variantCountByWord[rhsNorm, default: 1]
            if lhsVariants != rhsVariants { return lhsVariants < rhsVariants }

            let lhsSeen = seenWordsByStudent.contains(lhsNorm)
            let rhsSeen = seenWordsByStudent.contains(rhsNorm)
            if lhsSeen != rhsSeen { return lhsSeen }

            return false
        }

        var chosenWords = Set<String>()
        var result: [VerifiedTarget] = []
        for ex in prioritized {
            let norm = SpellingJudge.normalize(ex.expectedAnswer).localizedLowercase
            guard !chosenWords.contains(norm) else { continue }
            chosenWords.insert(norm)
            result.append(VerifiedTarget(
                ruleId: ex.ruleId,
                targetWord: ex.expectedAnswer,
                clue: ex.clue ?? "Typ het ontbrekende woord",
                commonMistake: ex.commonMistake ?? "",
                caseSensitive: ex.caseSensitive,
                explanation: ex.explanation
            ))
            if result.count >= limit { break }
        }
        return result
    }

    // MARK: - Step 3: Gemini REST API Call (Zero SDK Dependencies)

    private func requestGeminiSentences(
        titles: [String],
        targets: [VerifiedTarget],
        apiKey: String
    ) async throws -> [GeneratedItem] {
        let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=\(apiKey)")!

        let targetLines = targets.map {
            "- ruleId: \"\($0.ruleId)\", targetWord: \"\($0.targetWord)\" (opdracht/hint die de leerling ziet: \($0.clue))"
        }.joined(separator: "\n")

        let prompt = """
        Je bent een Vlaamse leerkracht Nederlands (4e middelbaar).
        Schrijf voor elk van de onderstaande GEVERIFIEERDE doelwoorden exact één frisse, originele, natuurlijke Belgisch-Nederlandse (Vlaamse) invulzin voor een 14-jarige tiener.
        Laat je inspireren door deze recente YouTube-titels (gebruik afwisselende thema's: tech/smartphones, ruimtevaart/Starship, voetbal/Real Madrid, Vlaamse YouTube, gaming, challenges):
        \(titles.map { "- \($0)" }.joined(separator: "\n"))

        STRIKTE REGELS:
        1. Gebruik EXACT '___' (drie underscores) op de plaats waar het doelwoord hoort.
        2. Het doelwoord moet grammaticaal 100% kloppen in de zin zonder verbuiging aan te passen, en moet logisch passen bij de opdracht/hint.
        3. Schrijf het doelwoord ZELF nergens anders in de zin.
        4. Alle andere woorden in de zin moeten foutloos volgens het Groene Boekje gespeld zijn.
        5. Maak elke zin echt afwisselend en concreet (geen saaie schoolzinnen).
        6. Retourneer enkel geldige JSON als array van objecten met velden: ruleId, targetWord, promptSentence, topicTag.

        Doelwoorden:
        \(targetLines)
        """

        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "temperature": 0.85,
                "responseMimeType": "application/json"
            ]
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw NSError(domain: "GeminiAPI", code: 1, userInfo: [NSLocalizedDescriptionKey: "Gemini HTTP fout"])
        }

        // Extract text candidate from Gemini response envelope
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let candidates = json?["candidates"] as? [[String: Any]]
        let content = candidates?.first?["content"] as? [String: Any]
        let parts = content?["parts"] as? [[String: Any]]
        guard let text = parts?.first?["text"] as? String,
              let innerData = text.data(using: .utf8) else {
            return []
        }

        return try JSONDecoder().decode([GeneratedItem].self, from: innerData)
    }
}

// MARK: - Lightweight XMLParser for YouTube RSS

private final class YouTubeRSSTitleParser: NSObject, XMLParserDelegate {
    private var inEntry = false
    private var inTitle = false
    private var buffer = ""
    private var titles: [String] = []

    func parse(data: Data) -> [String] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return titles
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "entry" { inEntry = true }
        if inEntry && elementName == "title" {
            inTitle = true
            buffer = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inTitle { buffer += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "title" && inTitle {
            inTitle = false
            let cleaned = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty { titles.append(cleaned) }
        }
        if elementName == "entry" { inEntry = false }
    }
}
