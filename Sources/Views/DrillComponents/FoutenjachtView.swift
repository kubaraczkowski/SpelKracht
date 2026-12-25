import SwiftUI

/// Interactive "Foutenjacht" (Spot & Fix): displays a short paragraph as tappable tokens.
/// The student taps misspelled words and types the correction (autocorrect OFF).
struct FoutenjachtView: View {
    let exercise: ExerciseRecord
    let onComplete: (_ firstTryPerfect: Bool, _ summary: String) -> Void

    @State private var fixedWrongTokens: Set<String> = []
    @State private var activeTarget: FoutenjachtTargetDTO?
    @State private var correctionInput: String = ""
    @State private var wrongTaps: Int = 0
    @State private var feedbackMessage: String?

    private var targets: [FoutenjachtTargetDTO] {
        exercise.foutenjachtTargets
    }

    private var words: [String] {
        (exercise.paragraph ?? "").components(separatedBy: .whitespaces).filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Foutenjacht", systemImage: "magnifyingglass")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                Spacer()
                Text("\(fixedWrongTokens.count)/\(targets.count) gevonden")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(fixedWrongTokens.count == targets.count ? .green : .orange)
            }

            Text(exercise.promptSentence)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            // Wrapping token flow
            FlowWordLayout(spacing: 6) {
                ForEach(Array(words.enumerated()), id: \.offset) { _, rawWord in
                    let clean = stripPunctuation(rawWord)
                    let matchedTarget = targets.first { $0.wrongToken == clean }
                    let isFixed = matchedTarget.map { fixedWrongTokens.contains($0.wrongToken) } ?? false

                    Button {
                        handleWordTap(cleanWord: clean)
                    } label: {
                        Text(isFixed ? rawWord.replacingOccurrences(of: clean, with: matchedTarget!.correctToken) : rawWord)
                            .font(.body.weight(isFixed ? .bold : .regular))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(tokenBackground(isFixed: isFixed, isSelected: activeTarget?.wrongToken == clean))
                            .foregroundStyle(isFixed ? .green : .primary)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .disabled(isFixed)
                }
            }
            .padding()
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))

            if let target = activeTarget {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Verbeter '\(target.wrongToken)':")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)

                    HStack(spacing: 10) {
                        NoCheatTextField(
                            text: $correctionInput,
                            placeholder: "Juiste spelling...",
                            allowCapitalization: target.correctToken.first?.isUppercase == true,
                            onSubmit: submitCorrection
                        )
                        .padding(.horizontal, 12)
                        .frame(height: 46)
                        .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 10))

                        Button("OK", action: submitCorrection)
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                    }
                }
                .padding()
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            }

            if let msg = feedbackMessage {
                Text(msg)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: exercise.exerciseId) { _, _ in
            fixedWrongTokens = []
            activeTarget = nil
            correctionInput = ""
            wrongTaps = 0
            feedbackMessage = nil
        }
    }

    private func tokenBackground(isFixed: Bool, isSelected: Bool) -> Color {
        if isFixed { return .green.opacity(0.18) }
        if isSelected { return .orange.opacity(0.28) }
        return .clear
    }

    private func handleWordTap(cleanWord: String) {
        if let target = targets.first(where: { $0.wrongToken == cleanWord }) {
            activeTarget = target
            correctionInput = ""
            feedbackMessage = "Goed gespot! Typ nu de juiste spelling."
        } else {
            wrongTaps += 1
            feedbackMessage = "'\(cleanWord)' is juist gespeld — zoek verder!"
        }
    }

    private func submitCorrection() {
        guard let target = activeTarget else { return }
        let isCaseSensitive = target.correctToken.first?.isUppercase == true
        if SpellingJudge.isCorrect(submitted: correctionInput, expected: target.correctToken, caseSensitive: isCaseSensitive) {
            fixedWrongTokens.insert(target.wrongToken)
            feedbackMessage = "Top! \(target.explanation)"
            activeTarget = nil
            correctionInput = ""

            if fixedWrongTokens.count == targets.count {
                let perfect = (wrongTaps <= 1)
                onComplete(perfect, targets.map(\.correctToken).joined(separator: "|"))
            }
        } else {
            wrongTaps += 1
            feedbackMessage = "Nog niet helemaal. Tip: \(target.explanation)"
        }
    }

    private func stripPunctuation(_ word: String) -> String {
        word.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:\"()"))
    }
}

/// Simple SwiftUI Layout that wraps word buttons onto multiple lines.
struct FlowWordLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
