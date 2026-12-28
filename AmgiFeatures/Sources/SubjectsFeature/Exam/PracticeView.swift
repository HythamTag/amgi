//
//  PracticeView.swift
//  SubjectsFeature
//

import AnkiBackend
import AnkiKit
import AppShared
import Charts
import SwiftUI
import Theme
import UI

/// Everything to practise with in one folder: an exam from the cards, maps,
/// covers and derivations to know by heart, the exams and worksheets among the
/// files, and how good it was so far.
struct PracticeView: View {
    let store: FolderStore
    let subject: Subject
    let files: [SubjectFile]
    /// `nil` when the folder has no cards.
    let deck: DeckTreeNode?
    /// Changes when an exam was closed.
    let changes: Int
    let onNew: () -> Void
    let onStart: (SubjectFile) -> Void
    let onOpen: (ExamRun) -> Void
    let onStudy: ([Int64]) -> Void
    let onTest: (SelfTest) -> Void

    private var documents: [SubjectFile] { files.filter { $0.kind == nil } }

    /// Reading the tries of hundreds of sheets takes a moment.
    private struct Loaded: Sendable {
        var sheets: [SubjectFile] = []
        var solved: Set<SubjectFile.ID> = []
        var bySheet: [SubjectFile.ID: [KeptTry]] = [:]
        var fromCards: [KeptTry] = []
        var tests: [SelfTest] = []

        var all: [KeptTry] { (bySheet.values.flatMap(\.self) + fromCards).sorted { $0.exam.started > $1.exam.started } }
    }

    private struct Key: Equatable {
        let files: [SubjectFile.ID]
        let changes: Int
    }

    @State private var loaded: Loaded?
    @State private var search = ""
    @State private var showsAllTests = false
    @State private var deleting: KeptTry?
    @Environment(\.palette) private var palette

    var body: some View {
        List {
            if let loaded {
                newExam
                let open = loaded.all.filter { $0.exam.handedIn == nil }
                if !open.isEmpty { unfinished(open) }
                tests(loaded.tests)
                let checked = loaded.all.filter(\.exam.isChecked)
                if checked.count > 1 { results(checked) }
                weak(loaded)
                if !loaded.fromCards.isEmpty { cardExams(loaded.fromCards.filter { $0.exam.handedIn != nil }) }
                sheets(loaded)
            }
        }
        .groupedPage(isLeading: true)
        .navigationTitle(subject.name)
        .task(id: Key(files: files.map(\.id), changes: changes)) { await load() }
        .confirmationDialog(
            L("Delete this exam?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { kept in
            Button(L("Delete"), role: .destructive) { delete(kept) }
        } message: { _ in
            Text("Your answers in it are gone then. Your cards stay.", bundle: .module)
        }
    }

    // MARK: Sections

    private var newExam: some View {
        Section {
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                    Text("Practice Exam", bundle: .module)
                        .amgiFont(.sectionHeading)
                        .foregroundStyle(palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(deck == nil ? L("Give this folder some cards, and the app makes exams from them.")
                        : L("Like the real one: a clock, points, and no help. The questions come from your cards."))
                        .foregroundStyle(palette.textSecondary)
                }
                if deck != nil {
                    Button(action: onNew) {
                        // A list paints the symbol of a label in the colour
                        // of the button, and it is gone.
                        HStack(spacing: AmgiSpacing.sm) {
                            Image(systemName: "play.fill")
                            Text("Make an Exam…", bundle: .module)
                        }
                    }
                        .buttonStyle(.amgiProminent)
                        .buttonBorderShape(.capsule)
                        .controlSize(.large)
                        .accessibilityIdentifier("practice.new")
                }
            }
            .amgiFont(.body)
            .padding(.vertical, AmgiSpacing.sm)
        }
        .groupedRows()
    }

    private func unfinished(_ tries: [KeptTry]) -> some View {
        Section {
            ForEach(tries) { row($0) }
        } header: {
            Text("Not Finished", bundle: .module)
        }
        .groupedRows()
    }

    /// Everything that hides an answer, wherever in the folder it is.
    @ViewBuilder
    private func tests(_ all: [SelfTest]) -> some View {
        let most = 6
        Section {
            ForEach(showsAllTests ? all : Array(all.prefix(most))) { test in
                Button { onTest(test) } label: { testRow(test) }
                    .accessibilityIdentifier("practice.test")
            }
            if all.count > most, !showsAllTests {
                Button(L("Show All \(all.count)")) { showsAllTests = true }
            }
        } header: {
            Text("Test Myself", bundle: .module)
        } footer: {
            if all.isEmpty {
                Text("Maps come here by themselves, and so do places you cover on a slide and derivations you write beside it.", bundle: .module)
            }
        }
        .groupedRows()
    }

    private func testRow(_ test: SelfTest) -> some View {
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

    private func results(_ checked: [KeptTry]) -> some View {
        Section {
            ResultChart(tries: checked.prefix(12).reversed().map(\.exam))
        } header: {
            Text("My Results", bundle: .module)
        } footer: {
            Text("Of 100. Each bar is one exam or sheet, the newest on the right.", bundle: .module)
        }
        .groupedRows()
    }

    @ViewBuilder
    private func weak(_ loaded: Loaded) -> some View {
        let exams = loaded.fromCards.map(\.exam), missed = ExamTry.missedNotes(exams)
        let topics = ExamTry.topics(exams).filter { $0.share < 0.7 }.prefix(4)
        if !topics.isEmpty || !missed.isEmpty {
            Section {
                ForEach(Array(topics)) { TopicBar(topic: $0).padding(.vertical, AmgiSpacing.xs) }
                if !missed.isEmpty {
                    Button(L("Study the \(L("\(missed.count) missed questions"))"), systemImage: "bolt") { onStudy(missed) }
                        .accessibilityIdentifier("practice.missed")
                }
            } header: {
                Text("Still Costs Points", bundle: .module)
            }
            .groupedRows()
        }
    }

    @ViewBuilder
    private func cardExams(_ tries: [KeptTry]) -> some View {
        if !tries.isEmpty {
            Section {
                ForEach(tries) { row($0) }
            } header: {
                Text("Exams From My Cards", bundle: .module)
            }
            .groupedRows()
        }
    }

    @ViewBuilder
    private func sheets(_ loaded: Loaded) -> some View {
        let found = search.isEmpty ? loaded.sheets : loaded.sheets.filter { $0.name.localizedStandardContains(search) }
        Section {
            if loaded.sheets.count > 12 {
                TextField(L("Find a sheet"), text: $search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            ForEach(found) { file in
                Button { onStart(file) } label: { sheetRow(file, loaded) }
                    .accessibilityIdentifier("practice.sheet")
            }
        } header: {
            Text("Exams and Worksheets", bundle: .module)
        } footer: {
            Text(loaded.sheets.isEmpty ? L("Files with “exam”, “worksheet” or “exercise” in their name come here by themselves.")
                : L("Every try gets a clean copy, so you can solve the same sheet again. Your earlier answers are kept."))
        }
        .groupedRows()
    }

    private func sheetRow(_ file: SubjectFile, _ loaded: Loaded) -> some View {
        let tries = loaded.bySheet[file.id] ?? []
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
            if let percent = tries.lazy.compactMap(\.exam.percent).first {
                Text(verbatim: "\(percent) %")
                    .amgiFont(.bodyEmphasis, .monospacedDigits)
                    .foregroundStyle(percent < 50 ? palette.warning : palette.positive)
            }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private func state(of tries: [KeptTry], hasSolution: Bool) -> String {
        guard let last = tries.first?.exam else { return hasSolution ? L("Not tried yet, with a solution") : L("Not tried yet") }
        return tries.count == 1 ? ExamText.result(last) : "\(L("\(tries.count) tries")), \(ExamText.result(last))"
    }

    private func row(_ kept: KeptTry) -> some View {
        Button { onOpen(ExamRun(kept, in: subject)) } label: { TryRow(exam: kept.exam, title: kept.sheet?.name) }
            .swipeActions(allowsFullSwipe: false) {
                Button(L("Delete"), systemImage: "trash", role: .destructive) { deleting = kept }
            }
            .contextMenu { Button(L("Delete"), systemImage: "trash", role: .destructive) { deleting = kept } }
            .accessibilityIdentifier("practice.try")
    }

    // MARK: Loading

    private func load() async {
        let store = store.files, subject = subject, all = files, documents = documents
        let found = try? await backendOffload {
            var loaded = Loaded()
            let known = ExamSheets(documents)
            loaded.sheets = known.sheets
            loaded.solved = Set(known.sheets.filter { known.solution(for: $0) != nil }.map(\.id))
            // Any document can have been solved, whatever its name is.
            for file in documents {
                let tries = store.tries(of: file, in: subject)
                guard !tries.isEmpty else { continue }
                loaded.bySheet[file.id] = tries
                if !known.sheets.contains(file) { loaded.sheets.append(file) }
            }
            loaded.fromCards = store.cardExams(in: subject)
            loaded.tests = all.flatMap { file in
                let writing = store.writing(on: file, of: subject)
                return SelfTest.all(in: file, writing.loadIndex()) { writing.ink(.derivation($0)) != nil }
            }
            return loaded
        }
        if !Task.isCancelled { loaded = found ?? Loaded() }
    }

    private func delete(_ kept: KeptTry) {
        do { try store.files.delete(kept) } catch { store.error = error.localizedDescription }
        Task { await load() }
    }
}

private struct ResultChart: View {
    /// The oldest first.
    let tries: [ExamTry]

    @Environment(\.palette) private var palette

    var body: some View {
        Chart(Array(tries.enumerated()), id: \.element.id) { index, exam in
            let percent = exam.percent ?? 0
            BarMark(x: .value(L("Exam"), String(index)), y: .value(L("Points"), percent), width: .ratio(0.6))
                .foregroundStyle(percent < 50 ? palette.warning : palette.positive)
                .cornerRadius(AmgiSpacing.xs)
                .annotation(position: .top) {
                    Text(percent, format: .number)
                        .amgiFont(.captionBold, .monospacedDigits)
                        .foregroundStyle(palette.textPrimary)
                }
                .accessibilityLabel(exam.started.formatted(date: .abbreviated, time: .omitted))
                .accessibilityValue("\(percent) %")
        }
        .chartYScale(domain: 0...110)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks { mark in
                AxisValueLabel {
                    if let text = mark.as(String.self), let index = Int(text), tries.indices.contains(index) {
                        Text(tries[index].started, format: .dateTime.day().month(.abbreviated))
                            .amgiFont(.micro)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
            }
        }
        .frame(height: 180)
        .padding(.vertical, AmgiSpacing.sm)
    }
}
