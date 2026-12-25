import Foundation
import SwiftData

/// Hybrid Pipeline:
/// 1. Fetches recent video titles from public YouTube RSS feeds (free, no scraping/API key needed).
/// 2. Selects verified target words from the student's weakest Dutch rules.
/// 3. Calls Gemini REST API (`gemini-2.5-flash`) with structured JSON output to wrap those EXACT
///    verified target words in fun Belgian-Dutch (`nl-BE`) sentences about his favorite channels.
/// 4. Deterministically validates every item before persisting to SwiftData so the LLM can never
///    introduce wrong Dutch spelling answers.
final class YouTubeSentenceService: Sendable {
    static let shared = YouTubeSentenceService()
    private init() {}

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

    @MainActor
    func generateThemedBatch(
        channelIDs: [String],
        apiKey: String,
        context: ModelContext,
        batchSize: Int = 10
    ) async throws -> Int {
        let titles = await fetchRecentTitles(channelIDs: channelIDs)
        let targets = pickVerifiedTargets(context: context, limit: batchSize)
        guard !targets.isEmpty else { return 0 }

        let generated = try await requestGeminiSentences(
            titles: titles.isEmpty ? ["MrBeast 100 uur overleven", "Extreme bouwuitdaging"] : titles,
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

        try? context.save()
        AppConfig.sharedDefaults.set(AppConfig.todayISO, forKey: AppConfig.SharedKey.lastGeminiSyncISO)
        return insertedCount
    }

    // MARK: - Step 1: Free YouTube RSS Feed Parser

    private func fetchRecentTitles(channelIDs: [String]) async -> [String] {
        var allTitles: [String] = []
        for id in channelIDs.prefix(6) {
            guard let url = URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(id)") else { continue }
            if let (data, _) = try? await URLSession.shared.data(from: url) {
                let parser = YouTubeRSSTitleParser()
                let parsed = parser.parse(data: data)
                allTitles.append(contentsOf: parsed.prefix(4))
            }
        }
        return allTitles
    }

    // MARK: - Step 2: Select Verified Targets from Weak Rules

    @MainActor
    private func pickVerifiedTargets(context: ModelContext, limit: Int) -> [VerifiedTarget] {
        let masteries = ((try? context.fetch(FetchDescriptor<RuleMastery>())) ?? [])
            .sorted { ($0.masteryScore - ($0.isStealthBoosted ? 0.35 : 0)) < ($1.masteryScore - ($1.isStealthBoosted ? 0.35 : 0)) }
        let weakRules = Set(masteries.prefix(6).map(\.ruleId))

        let seedExercises = ((try? context.fetch(FetchDescriptor<ExerciseRecord>())) ?? [])
            .filter { !$0.isAIGenerated && $0.mode != .foutenjacht && weakRules.contains($0.ruleId) }
            .shuffled()

        var seenWords = Set<String>()
        var result: [VerifiedTarget] = []
        for ex in seedExercises {
            guard !seenWords.contains(ex.expectedAnswer) else { continue }
            seenWords.insert(ex.expectedAnswer)
            result.append(VerifiedTarget(
                ruleId: ex.ruleId,
                targetWord: ex.expectedAnswer,
                clue: ex.clue ?? "vul in",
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
            "- ruleId: \"\($0.ruleId)\", targetWord: \"\($0.targetWord)\" (betekenis/hint: \($0.clue))"
        }.joined(separator: "\n")

        let prompt = """
        Je bent een Vlaamse leerkracht Nederlands (4e middelbaar).
        Schrijf voor elk van de onderstaande GEVERIFIEERDE doelwoorden exact één korte, natuurlijke Belgisch-Nederlandse (Vlaamse) invulzin voor een 15-jarige tiener.
        Laat je inspireren door deze recente YouTube-titels:
        \(titles.map { "- \($0)" }.joined(separator: "\n"))

        STRIKTE REGELS:
        1. Gebruik EXACT '___' (drie underscores) op de plaats waar het doelwoord hoort.
        2. Het doelwoord moet grammaticaal 100% kloppen in de zin zonder verbuiging aan te passen!
        3. Schrijf het doelwoord ZELF nergens anders in de zin.
        4. Alle andere woorden in de zin moeten foutloos volgens het Groene Boekje gespeld zijn.
        5. Retourneer enkel geldige JSON als array van objecten met velden: ruleId, targetWord, promptSentence, topicTag.

        Doelwoorden:
        \(targetLines)
        """

        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "temperature": 0.7,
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
