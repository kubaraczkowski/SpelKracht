import SwiftUI

struct QuickReflexView: View {
    let exercise: ExerciseRecord
    let isLocked: Bool
    let onSelect: (String) -> Void

    @State private var shuffledOptions: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Label("Snelle Reflex", systemImage: "bolt.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.cyan)
                Spacer()
                Text(exercise.topicTag)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.cyan.opacity(0.18), in: Capsule())
                    .foregroundStyle(.cyan)
            }

            highlightedSentence(exercise.promptSentence)
                .font(.title3.weight(.medium))
                .lineSpacing(6)

            VStack(spacing: 12) {
                ForEach(shuffledOptions, id: \.self) { option in
                    Button {
                        guard !isLocked else { return }
                        onSelect(option)
                    } label: {
                        HStack {
                            Text(option)
                                .font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .frame(maxWidth: .infinity)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(Color.cyan.opacity(0.35), lineWidth: 1.2)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isLocked)
                }
            }
        }
        .onAppear {
            shuffledOptions = exercise.options.shuffled()
        }
        .onChange(of: exercise.exerciseId) { _, _ in
            shuffledOptions = exercise.options.shuffled()
        }
    }

    private func highlightedSentence(_ raw: String) -> Text {
        let parts = raw.components(separatedBy: "___")
        guard parts.count > 1 else { return Text(raw) }
        var combined = Text(parts[0])
        for part in parts.dropFirst() {
            combined = combined + Text(" _______ ").foregroundColor(.cyan).bold() + Text(part)
        }
        return combined
    }
}
