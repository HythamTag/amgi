//
//  AskPromptsView.swift
//  SubjectsFeature
//

import AppCore
package import Foundation
import OSLog
import Observation
package import SwiftUI
import Theme

@Observable @MainActor
package final class AskPromptLibrary {
    package struct Prompt: Codable, Equatable, Identifiable, Sendable {
        package var id: String
        package var name: String
        package var instructions: String
        package var isStarter: Bool

        package init(id: String, name: String, instructions: String, isStarter: Bool = false) {
            self.id = id
            self.name = name
            self.instructions = instructions
            self.isStarter = isStarter
        }
    }

    package static let key = "assistant.prompts"
    package static let legacyKey = "assistant.questions"
    package static let shared = AskPromptLibrary()

    package private(set) var prompts: [Prompt]
    package private(set) var problem: String?
    package private(set) var needsRestore = false

    @ObservationIgnored private let defaults: UserDefaults

    package init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let old = defaults.stringArray(forKey: Self.legacyKey) ?? []
        if let data = defaults.data(forKey: Self.key) {
            do {
                prompts = try JSONDecoder().decode([Prompt].self, from: data)
                defaults.removeObject(forKey: Self.legacyKey)
            } catch {
                prompts = Self.starters + old.map {
                    Prompt(id: "saved-\(UUID().uuidString)", name: $0, instructions: $0)
                }
                problem = L("Saved prompts could not be loaded. Restore starter prompts to replace them.")
                needsRestore = true
                AppCore.Log.reader.error("Could not load the AI prompt library")
            }
        } else {
            prompts = Self.starters + old.map {
                Prompt(id: "saved-\(UUID().uuidString)", name: $0, instructions: $0)
            }
            if persist() { defaults.removeObject(forKey: Self.legacyKey) }
        }
    }

    func matching(_ query: String) -> [Prompt] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return prompts }
        return prompts.filter { $0.name.localizedCaseInsensitiveContains(term) || $0.instructions.localizedCaseInsensitiveContains(term) }
    }

    package func prompt(id: String) -> Prompt? {
        prompts.first { $0.id == id }
    }

    package func save(_ prompt: Prompt) {
        guard !needsRestore else { return }
        var prompt = prompt
        prompt.name = prompt.name.trimmingCharacters(in: .whitespacesAndNewlines)
        prompt.instructions = prompt.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.name.isEmpty, !prompt.instructions.isEmpty else { return }
        if let index = prompts.firstIndex(where: { $0.id == prompt.id }) {
            prompts[index] = prompt
        } else {
            prompts.append(prompt)
        }
        persist()
    }

    package func saveQuestionAsPrompt(_ question: String, instructions: String? = nil) {
        guard !needsRestore else { return }
        let name = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let instructions = (instructions ?? question).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !instructions.isEmpty else { return }
        prompts.append(Prompt(id: "saved-\(UUID().uuidString)", name: name, instructions: instructions))
        persist()
    }

    package func delete(_ prompt: Prompt) {
        guard !needsRestore else { return }
        prompts.removeAll { $0.id == prompt.id }
        persist()
    }

    package func move(from source: IndexSet, to destination: Int) {
        guard !needsRestore else { return }
        prompts.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    package func restoreStarterPrompts() {
        prompts = Self.starters + prompts.filter { !$0.isStarter }
        needsRestore = false
        if persist() { defaults.removeObject(forKey: Self.legacyKey) }
    }

    @discardableResult
    private func persist() -> Bool {
        do {
            defaults.set(try JSONEncoder().encode(prompts), forKey: Self.key)
            problem = nil
            return true
        } catch {
            problem = L("Prompts could not be saved.")
            AppCore.Log.reader.error("Could not save the AI prompt library")
            return false
        }
    }

    private static var starters: [Prompt] {
        [
            Prompt(
                id: "simplify", name: L("Explain it more simply"),
                instructions: L("Explain the selected answer in simpler words. Keep the important meaning and formulas."),
                isStarter: true
            ),
            Prompt(
                id: "example", name: L("Give me an example"),
                instructions: L("Give one concrete example that makes the selected answer easier to understand."),
                isStarter: true
            ),
            Prompt(
                id: "why", name: L("Why is that true?"),
                instructions: L("Explain why the selected answer is true, using the key reasoning."),
                isStarter: true
            ),
            Prompt(
                id: "quiz", name: L("Ask me a question about it"),
                instructions: L("Ask one short question that checks whether I understand the selected answer. Do not give the answer yet."),
                isStarter: true
            ),
        ]
    }
}

package struct AskPromptsView: View {
    @State private var library: AskPromptLibrary
    @State private var search = ""
    private let run: ((AskPromptLibrary.Prompt) -> Void)?
    @State private var draft = AskPromptLibrary.Prompt(id: UUID().uuidString, name: "", instructions: "")
    @State private var isEditing = false
    @State private var restoresDefaults = false
    @Environment(\.palette) private var palette

    package init(library: AskPromptLibrary = .shared, run: ((AskPromptLibrary.Prompt) -> Void)? = nil) {
        _library = State(initialValue: library)
        self.run = run
    }

    package var body: some View {
        if let run {
            List {
                ForEach(library.matching(search)) { prompt in
                    row(prompt) { run(prompt) }
                }
                NavigationLink(L("Manage Prompts")) { AskPromptsView(library: library) }
            }
            .navigationTitle(L("Prompts"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: L("Search prompts"))
        } else {
            editor
        }
    }

    private func row(_ prompt: AskPromptLibrary.Prompt, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(prompt.name).foregroundStyle(palette.textPrimary)
                Text(prompt.instructions)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ask.prompt.\(prompt.id)")
    }

    private var editor: some View {
        List {
            if let problem = library.problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(palette.danger)
                }
            }

            Section {
                ForEach(library.prompts) { prompt in
                    row(prompt) {
                        draft = prompt
                        isEditing = true
                    }
                    .swipeActions {
                        Button(L("Delete"), systemImage: "trash", role: .destructive) { library.delete(prompt) }
                    }
                }
                .onMove(perform: library.move)
                .onDelete { offsets in
                    for index in offsets.sorted(by: >) { library.delete(library.prompts[index]) }
                }
            } header: {
                Text(L("Prompts"))
            } footer: {
                Text(L("Choose a prompt to edit it. Drag to change the order."))
            }
            .disabled(library.needsRestore)

            Section {
                Button(L("Add a Prompt"), systemImage: "plus") {
                    draft = AskPromptLibrary.Prompt(id: UUID().uuidString, name: "", instructions: "")
                    isEditing = true
                }
                .disabled(library.needsRestore)
                Button(L("Restore Starter Prompts"), systemImage: "arrow.uturn.backward") {
                    restoresDefaults = true
                }
            }
        }
        .navigationTitle(L("Manage Prompts"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .sheet(isPresented: $isEditing) {
            PromptEditor(prompt: $draft) {
                library.save(draft)
                isEditing = false
            }
        }
        .confirmationDialog(L("Restore the original starter prompts?"), isPresented: $restoresDefaults) {
            Button(L("Restore"), role: .destructive) { library.restoreStarterPrompts() }
            Button(L("Cancel"), role: .cancel) {}
        }
    }
}

private struct PromptEditor: View {
    @Binding var prompt: AskPromptLibrary.Prompt
    let save: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField(L("Prompt name"), text: $prompt.name)
                    .accessibilityIdentifier("ask.prompt.name")
                Section(L("Instructions")) {
                    TextEditor(text: $prompt.instructions)
                        .frame(minHeight: 180)
                        .accessibilityIdentifier("ask.prompt.instructions")
                }
            }
            .navigationTitle(L("Edit Prompt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save"), action: save)
                        .disabled(prompt.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                  prompt.instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
