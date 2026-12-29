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
                            Button { onStart(file) } label: { SheetRow(file: file, loaded: loaded) }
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
}

/// Everything that hides an answer, wherever in the folder it is.
struct PracticeMemory: View {
    let model: PracticeModel
    let onTest: (SelfTest) -> Void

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
                    Button { onTest(test) } label: { SelfTestRow(test: test) }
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
}

/// Something to do: what it is, and how far it is.
struct StudyRow<Trailing: View>: View {
    let title: String
    let detail: String
    let symbol: String
    @ViewBuilder let trailing: Trailing

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            Image(systemName: symbol)
                .foregroundStyle(palette.accent)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(verbatim: title).amgiFont(.body).foregroundStyle(palette.textPrimary)
                Text(verbatim: detail).amgiFont(.caption, .monospacedDigits).foregroundStyle(palette.textSecondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            trailing
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

/// A sheet to solve, and how it went the last time.
struct SheetRow: View {
    let file: SubjectFile
    let loaded: PracticeModel.Loaded

    var body: some View {
        let tries = loaded.tries(of: file)
        StudyRow(title: file.name, detail: state(of: tries), symbol: tries.isEmpty ? "doc.text" : "doc.text.fill") {
            if let percent = tries.lazy.compactMap(\.exam.percent).first { PercentText(percent: percent) }
        }
    }

    private func state(of tries: [KeptTry]) -> String {
        guard let last = tries.first?.exam else { return loaded.solved.contains(file.id) ? L("Not tried yet, with its answers") : L("Not tried yet") }
        return tries.count == 1 ? ExamText.result(last) : "\(L("\(tries.count) tries")), \(ExamText.result(last))"
    }
}

struct SelfTestRow: View {
    let test: SelfTest

    var body: some View { StudyRow(title: test.title, detail: test.detail, symbol: test.symbol) { PlayMark() } }
}

/// A tap starts it at once.
struct PlayMark: View {
    @Environment(\.palette) private var palette

    var body: some View { Image(systemName: "play.fill").foregroundStyle(palette.accent).accessibilityHidden(true) }
}
