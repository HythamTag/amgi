//
//  PracticeLists.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme
import UI

/// The sheets of a folder to solve, each with its answers beside it.
struct PracticeSheets: View {
    let model: PracticeModel
    let onStart: (SubjectFile) -> Void
    let actions: TopicActions

    @State private var search = ""
    @State private var showsTopics = false
    @State private var topic: ExerciseTopic?
    @Environment(\.palette) private var palette

    private var topics: [ExerciseTopic] { model.topics ?? [] }

    var body: some View {
        List {
            if !topics.isEmpty, search.isEmpty {
                Picker(L("Show"), selection: $showsTopics) {
                    Text("By Sheet", bundle: .module).tag(false)
                    Text("By Topic", bundle: .module).tag(true)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("practice.by")
            }
            if showsTopics, search.isEmpty, !topics.isEmpty {
                PracticeTopics(model: model, topics: topics) { topic = $0 }
            } else if let loaded = model.loaded {
                let groups = loaded.groups(search)
                ForEach(groups, id: \.folder) { group in
                    Section {
                        ForEach(group.sheets) { file in
                            Button { onStart(file) } label: { row(file, loaded) }
                                .accessibilityIdentifier("practice.sheet")
                        }
                    } header: {
                        if !group.folder.isEmpty { Text(group.folder) }
                    } footer: {
                        if group.folder == groups.last?.folder {
                            Text("Every try gets a clean copy, so you can solve the same sheet again. Your earlier answers are kept.", bundle: .module)
                        }
                    }
                    .groupedRows()
                }
            }
        }
        .groupedPage()
        .overlay {
            if !search.isEmpty, model.loaded?.groups(search).isEmpty == true { ContentUnavailableView.search(text: search) }
        }
        .searchable(text: $search, prompt: L("Find a sheet"))
        .task(id: model.loaded?.sheets.map(\.id)) { await model.loadTopics() }
        .navigationDestination(item: $topic) { TopicExercises(model: model, topic: $0, actions: actions).sideMenuButton() }
        .navigationTitle(L("Questions and Old Exams"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ file: SubjectFile, _ loaded: PracticeModel.Loaded) -> some View {
        let tries = loaded.tries(of: file)
        return HStack(spacing: AmgiSpacing.md) {
            Image(systemName: tries.isEmpty ? "doc.text" : "doc.text.fill")
                .foregroundStyle(palette.accent)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(file.name).amgiFont(.body).foregroundStyle(palette.textPrimary)
                Text(state(of: tries, hasSolution: loaded.solved.contains(file.id)))
                    .amgiFont(.caption, .monospacedDigits)
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer(minLength: 0)
            if let percent = tries.lazy.compactMap(\.exam.percent).first { PercentText(percent: percent) }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private func state(of tries: [KeptTry], hasSolution: Bool) -> String {
        guard let last = tries.first?.exam else { return hasSolution ? L("Not tried yet, with its answers") : L("Not tried yet") }
        return tries.count == 1 ? ExamText.result(last) : "\(L("\(tries.count) tries")), \(ExamText.result(last))"
    }
}

/// Everything that hides an answer, wherever in the folder it is.
struct PracticeMemory: View {
    let model: PracticeModel
    let onTest: (SelfTest) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        List {
            section(L("Maps"), { if case .map = $0 { true } else { false } }, L("The boxes are closed. Say what is inside, or draw the whole map again."))
            section(L("Covered Places"), { if case .covers = $0 { true } else { false } }, L("Say what is under each cover, then lift it."))
            section(L("Derivations"), {
                switch $0 {
                case .derivation, .boxDerivation: true
                case .map, .covers: false
                }
            }, L("Write the steps again, then compare them with yours."))
        }
        .groupedPage()
        .navigationTitle(L("From Memory"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func section(_ title: String, _ isIn: (SelfTest.Kind) -> Bool, _ help: String) -> some View {
        let tests = (model.loaded?.tests ?? []).filter { isIn($0.kind) }
        if !tests.isEmpty {
            Section {
                ForEach(tests) { test in
                    Button { onTest(test) } label: { row(test) }
                        .accessibilityIdentifier("practice.test")
                }
            } header: {
                Text(title)
            } footer: {
                Text(help)
            }
            .groupedRows()
        }
    }

    private func row(_ test: SelfTest) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            Image(systemName: test.symbol)
                .foregroundStyle(palette.accent)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(test.title).amgiFont(.body).foregroundStyle(palette.textPrimary)
                Text(test.detail).amgiFont(.caption).foregroundStyle(palette.textSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "play.fill").foregroundStyle(palette.accent).accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
