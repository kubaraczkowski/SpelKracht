import SwiftUI
import SwiftData

struct SkillMapView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \RuleMastery.category) private var masteries: [RuleMastery]
    @Query(sort: \PersonalMistake.createdAt, order: .reverse) private var personalMistakes: [PersonalMistake]

    @State private var showAddMistakeSheet = false
    @State private var focusedSession: HomeDashboardView.ActiveSession?

    private var groupedCategories: [(String, [RuleMastery])] {
        let grouped = Dictionary(grouping: masteries, by: \.category)
        return grouped.sorted { $0.key < $1.key }
    }

    var body: some View {
        List {
            Section {
                Button {
                    showAddMistakeSheet = true
                } label: {
                    Label("Voeg fout uit schooltoets toe", systemImage: "plus.circle.fill")
                        .font(.headline)
                        .foregroundStyle(.indigo)
                }

                ForEach(personalMistakes.prefix(5)) { mistake in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(mistake.wrongSpelling)
                                    .strikethrough()
                                    .foregroundStyle(.red)
                                Image(systemName: "arrow.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(mistake.correctSpelling)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.green)
                            }
                            if !mistake.contextSentence.isEmpty {
                                Text(mistake.contextSentence)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                    }
                }
            } header: {
                Text("Eigen Foutenbank")
            }

            ForEach(groupedCategories, id: \.0) { category, rules in
                Section(category) {
                    ForEach(rules) { rule in
                        Button {
                            let items = SpacedRepetitionEngine.buildFocusedSession(ruleId: rule.ruleId, context: context)
                            if !items.isEmpty {
                                focusedSession = HomeDashboardView.ActiveSession(kind: .focusedRule, exercises: items)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(rule.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(Int(rule.masteryScore * 100))%")
                                        .font(.caption.bold())
                                        .foregroundStyle(color(for: rule.masteryScore))
                                }
                                ProgressView(value: rule.masteryScore)
                                    .tint(color(for: rule.masteryScore))
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        .navigationTitle("Regels & Fouten")
        .sheet(isPresented: $showAddMistakeSheet) {
            AddPersonalMistakeSheet(rules: masteries)
        }
        .fullScreenCover(item: $focusedSession) { session in
            NavigationStack {
                DrillSessionView(sessionKind: session.kind, exercises: session.exercises)
            }
        }
    }

    private func color(for score: Double) -> Color {
        if score >= 0.8 { return .green }
        if score >= 0.55 { return .orange }
        return .red
    }
}

struct AddPersonalMistakeSheet: View {
    let rules: [RuleMastery]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var wrongWord = ""
    @State private var correctWord = ""
    @State private var sentence = ""
    @State private var selectedRuleId = "basis.g_ch"

    var body: some View {
        NavigationStack {
            Form {
                Section("Fout uit toets of taak") {
                    TextField("Wat je fout schreef (bv. tog)", text: $wrongWord)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                    TextField("Juiste spelling (bv. toch)", text: $correctWord)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                    TextField("Optionele voorbeeldzin", text: $sentence)
                }

                Section("Regelcategorie") {
                    Picker("Regel", selection: $selectedRuleId) {
                        ForEach(rules) { rule in
                            Text(rule.title).tag(rule.ruleId)
                        }
                    }
                }
            }
            .navigationTitle("Eigen fout toevoegen")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuleer") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bewaar") {
                        let mistake = PersonalMistake(
                            wrongSpelling: wrongWord.trimmingCharacters(in: .whitespaces),
                            correctSpelling: correctWord.trimmingCharacters(in: .whitespaces),
                            contextSentence: sentence.trimmingCharacters(in: .whitespaces),
                            ruleId: selectedRuleId,
                            addedByParent: false
                        )
                        context.insert(mistake)
                        SpacedRepetitionEngine.createExercise(from: mistake, context: context)
                        dismiss()
                    }
                    .disabled(wrongWord.isEmpty || correctWord.isEmpty)
                }
            }
        }
    }
}
