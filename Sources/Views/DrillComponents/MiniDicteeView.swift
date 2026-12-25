import SwiftUI
import AVFoundation

/// Spoken Flemish (nl-BE) mini-dictation using on-device AVSpeechSynthesizer.
/// Configures AVAudioSession to `.playback` so speech works even when the iPhone's
/// physical Silent/Mute switch is turned on.
@MainActor
final class FlemishSpeechSpeaker: NSObject, ObservableObject {
    private let synthesizer = AVSpeechSynthesizer()
    @Published var isSpeaking = false
    @Published var isVolumeVeryLow = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, slow: Bool = false) {
        configureAudioSession()

        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = bestDutchVoice()
        utterance.rate = slow ? 0.36 : 0.48
        utterance.pitchMultiplier = 1.0
        utterance.volume = 1.0
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            print("[FlemishSpeechSpeaker] AudioSession error: \(error)")
        }
        isVolumeVeryLow = session.outputVolume < 0.05
    }

    private func bestDutchVoice() -> AVSpeechSynthesisVoice? {
        let allVoices = AVSpeechSynthesisVoice.speechVoices()

        // Prefer Flemish (nl-BE), picking highest installed quality first
        let flemishVoices = allVoices
            .filter { $0.language.lowercased().hasPrefix("nl-be") }
            .sorted { $0.quality.rawValue > $1.quality.rawValue }
        if let flemish = flemishVoices.first {
            return flemish
        }

        // Fallback to Dutch (nl-NL)
        let dutchVoices = allVoices
            .filter { $0.language.lowercased().hasPrefix("nl") }
            .sorted { $0.quality.rawValue > $1.quality.rawValue }
        if let dutch = dutchVoices.first {
            return dutch
        }

        return AVSpeechSynthesisVoice(language: "nl-BE")
            ?? AVSpeechSynthesisVoice(language: "nl-NL")
    }
}

extension FlemishSpeechSpeaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }
}

struct MiniDicteeView: View {
    let exercise: ExerciseRecord
    let isLocked: Bool
    let onSubmit: (String) -> Void

    @StateObject private var speaker = FlemishSpeechSpeaker()
    @State private var input: String = ""

    private var spokenText: String {
        exercise.spokenSentence ?? exercise.promptSentence.replacingOccurrences(of: "___", with: exercise.expectedAnswer)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Label("Mini-dictee (Vlaams)", systemImage: "speaker.wave.2.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.purple)
                Spacer()
                Text(exercise.topicTag)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.purple.opacity(0.2), in: Capsule())
                    .foregroundStyle(.purple)
            }

            HStack(spacing: 12) {
                Button {
                    speaker.speak(spokenText, slow: false)
                } label: {
                    Label(speaker.isSpeaking ? "Bezig met voorlezen..." : "Beluister zin", systemImage: speaker.isSpeaking ? "waveform" : "play.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)

                Button {
                    speaker.speak(spokenText, slow: true)
                } label: {
                    Label("Traag", systemImage: "tortoise.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.vertical, 12)
                        .padding(.horizontal, 14)
                }
                .buttonStyle(.bordered)
                .tint(.purple)
            }

            if speaker.isVolumeVeryLow {
                Label("Geluid staat op stil — zet je mediavolume hoger met de volumeknoppen.", systemImage: "speaker.slash.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            highlightedSentence(exercise.promptSentence)
                .font(.title3.weight(.medium))
                .lineSpacing(6)

            if let clue = exercise.clue, !clue.isEmpty {
                Label(clue, systemImage: "lightbulb.fill")
                    .font(.subheadline)
                    .foregroundStyle(.purple.opacity(0.95))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.purple.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }

            NoCheatTextField(
                text: $input,
                placeholder: "Typ het ontbrekende woord...",
                allowCapitalization: exercise.caseSensitive,
                onSubmit: submitIfReady
            )
            .padding()
            .frame(height: 54)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.purple.opacity(0.45), lineWidth: 1.5)
            )
            .disabled(isLocked)

            Button(action: submitIfReady) {
                Text("Controleer")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
            .disabled(isLocked || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .onAppear {
            speaker.speak(spokenText, slow: false)
        }
        .onChange(of: exercise.exerciseId) { _, _ in
            input = ""
            speaker.speak(spokenText, slow: false)
        }
        .onDisappear {
            speaker.stop()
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
            combined = combined + Text(" _______ ").foregroundColor(.purple).bold() + Text(part)
        }
        return combined
    }
}
