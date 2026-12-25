import SwiftUI
import UIKit

/// UITextField wrapper that completely disables iOS autocorrect, spellcheck,
/// predictive text, and smart punctuation so iOS never quietly solves the spelling drill.
struct NoCheatTextField: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let allowCapitalization: Bool
    let onSubmit: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let tf = UITextField()
        tf.delegate = context.coordinator
        tf.placeholder = placeholder
        tf.font = .systemFont(ofSize: 20, weight: .semibold)
        tf.textColor = .white
        tf.tintColor = .systemIndigo
        tf.autocorrectionType = .no
        tf.spellCheckingType = .no
        tf.smartQuotesType = .no
        tf.smartDashesType = .no
        tf.smartInsertDeleteType = .no
        tf.autocapitalizationType = allowCapitalization ? .sentences : .none
        tf.returnKeyType = .done
        tf.clearButtonMode = .whileEditing
        if #available(iOS 17.0, *) {
            tf.inlinePredictionType = .no
        }
        tf.addTarget(context.coordinator, action: #selector(Coordinator.textChanged(_:)), for: .editingChanged)
        return tf
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        @Binding var text: String
        let onSubmit: () -> Void

        init(text: Binding<String>, onSubmit: @escaping () -> Void) {
            _text = text
            self.onSubmit = onSubmit
        }

        @objc func textChanged(_ sender: UITextField) {
            text = sender.text ?? ""
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            onSubmit()
            return true
        }
    }
}

struct TypingDrillView: View {
    let exercise: ExerciseRecord
    let isLocked: Bool
    let onSubmit: (String) -> Void

    @State private var input: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Label(exercise.mode.displayTitle, systemImage: exercise.mode.systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.indigo)
                Spacer()
                Text(exercise.topicTag)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.indigo.opacity(0.2), in: Capsule())
                    .foregroundStyle(.indigo)
            }

            highlightedSentence(exercise.promptSentence)
                .font(.title3.weight(.medium))
                .lineSpacing(6)

            if let clue = exercise.clue, !clue.isEmpty {
                Label(clue, systemImage: "lightbulb.fill")
                    .font(.subheadline)
                    .foregroundStyle(.indigo)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.indigo.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }

            NoCheatTextField(
                text: $input,
                placeholder: "Typ je antwoord...",
                allowCapitalization: exercise.caseSensitive,
                onSubmit: submitIfReady
            )
            .padding()
            .frame(height: 54)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.indigo.opacity(0.45), lineWidth: 1.5)
            )
            .disabled(isLocked)

            Button(action: submitIfReady) {
                Text("Controleer")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(.indigo)
            .disabled(isLocked || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .onChange(of: exercise.exerciseId) { _, _ in
            input = ""
        }
    }

    private func submitIfReady() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isLocked, !trimmed.isEmpty else { return }
        onSubmit(trimmed)
    }

    private func highlightedSentence(_ raw: String) -> Text {
        let parts = raw.components(separatedBy: "___")
        guard parts.count > 1 else { return Text(raw) }
        var combined = Text(parts[0])
        for part in parts.dropFirst() {
            combined = combined + Text(" _______ ").foregroundColor(.indigo).bold() + Text(part)
        }
        return combined
    }
}
