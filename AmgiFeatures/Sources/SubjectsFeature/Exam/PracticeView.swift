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

/// Practising in one folder: what is not finished, the three ways to practise,
/// and how good it was so far.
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
    let onRead: (SubjectFile) -> Void
    let onStudyDeck: (DeckID) -> Void

    private struct Key: Equatable {
        let files: [SubjectFile.ID]
        let changes: Int
    }

    private enum Page: Hashable { case sheets, topic(ExerciseTopic), memory }

    @State private var model = PracticeModel()
    @State private var page: Page?
    @State private var showsAllExams = false
    @State private var deleting: KeptTry?
    @State private var isWide = false
    @Environment(\.palette) private var palette

    var body: some View {
        List {
            if let loaded = model.loaded {
                let open = loaded.all.filter { $0.exam.handedIn == nil }
                if !open.isEmpty { unfinished(open) }
                ways(loaded)
                soFar(loaded)
            }
        }
        .groupedPage(isLeading: true)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { isWide = $0 }
        .navigationTitle(subject.name)
        .navigationDestination(item: $page) { page in
            switch page {
            case .sheets: PracticeSheets(model: model, onStart: onStart, actions: topicActions).sideMenuButton()
            case .topic(let topic): TopicExercises(model: model, topic: topic, actions: topicActions).sideMenuButton()
            case .memory: PracticeMemory(model: model, onTest: onTest).sideMenuButton()
            }
        }
        .task(id: Key(files: files.map(\.id), changes: changes)) {
            await model.load(files, of: subject, in: store.files)
            // From what is still hard it goes straight to more of it.
            if model.loaded?.all.contains(where: { $0.sheet != nil && $0.exam.isChecked }) == true { await model.loadTopics() }
        }
        .alert(
            L("Delete this exam?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
        ) { kept in
            Button(L("Delete"), role: .destructive) { delete(kept) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("Your answers in it are gone then. Your cards stay.", bundle: .module)
        }
    }

    // MARK: Go on

    private func unfinished(_ tries: [KeptTry]) -> some View {
        Section {
            ForEach(tries) { row($0) }
        } header: {
            Text("Go On", bundle: .module)
        }
        .groupedRows()
    }

    // MARK: Practise now

    private func ways(_ loaded: PracticeModel.Loaded) -> some View {
        let layout = isWide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: AmgiSpacing.md))
            : AnyLayout(VStackLayout(spacing: AmgiSpacing.md))
        return Section {
            layout {
                PracticeTile(
                    title: L("Exam From My Cards"), symbol: "timer",
                    text: deck == nil ? L("Give this folder some cards, and the app makes exams from them.") : L("With a clock and points, like the real one."),
                    action: deck == nil ? nil : onNew
                )
                .accessibilityIdentifier("practice.new")
                PracticeTile(
                    title: L("Questions and Old Exams"), symbol: "doc.text",
                    text: loaded.sheets.isEmpty ? L("Files with “exam”, “questions” or “worksheet” in their name come here by themselves.") : sheetsText(loaded),
                    action: loaded.sheets.isEmpty ? nil : { page = .sheets }
                )
                .accessibilityIdentifier("practice.sheets")
                PracticeTile(
                    title: L("From Memory"), symbol: "brain",
                    text: loaded.tests.isEmpty ? L("Maps come here by themselves, and so do places you cover on a slide and side pages you write beside it.")
                        : memoryText(loaded.tests),
                    action: loaded.tests.isEmpty ? nil : { page = .memory }
                )
                .accessibilityIdentifier("practice.memory")
            }
            .fixedSize(horizontal: false, vertical: true)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        } header: {
            Text("Practise Now", bundle: .module)
        }
    }

    private func sheetsText(_ loaded: PracticeModel.Loaded) -> String {
        let all = L("\(loaded.sheets.count) sheets"), solved = loaded.solved.count
        return solved == 0 ? all + "." : all + ". " + (solved == loaded.sheets.count ? L("All have their answers.") : L("\(solved) have their answers."))
    }

    private func memoryText(_ tests: [SelfTest]) -> String {
        var maps = 0, covers = 0, derivations = 0
        for test in tests {
            switch test.kind {
            case .map: maps += 1
            case .covers: covers += 1
            case .derivation, .boxDerivation: derivations += 1
            }
        }
        let parts = [
            maps > 0 ? L("\(maps) maps") : nil, covers > 0 ? L("\(covers) files with covers") : nil,
            derivations > 0 ? L("\(derivations) side pages") : nil,
        ]
        return parts.compactMap(\.self).joined(separator: ", ") + "."
    }

    // MARK: How it is going

    @ViewBuilder
    private func soFar(_ loaded: PracticeModel.Loaded) -> some View {
        let checked = loaded.all.filter { $0.exam.isChecked && $0.exam.part == nil }, exams = loaded.fromCards.map(\.exam)
        let missed = ExamTry.missedNotes(exams), topics = ExamTry.topics(loaded.all.map(\.exam)).filter { $0.share < 0.7 }.prefix(4)
        if checked.count > 1 || !topics.isEmpty || !missed.isEmpty {
            Section {
                if checked.count > 1 { ResultChart(tries: checked.prefix(12).reversed().map(\.exam)) }
                ForEach(Array(topics)) { weak in
                    if let topic = model.topics?.first(where: { $0.isPart(of: weak.name) }) {
                        Button { page = .topic(topic) } label: { TopicBar(topic: weak, isLink: true).padding(.vertical, AmgiSpacing.xs) }
                            .accessibilityHint(L("Shows all exercises about it"))
                            .accessibilityIdentifier("practice.weak")
                    } else {
                        TopicBar(topic: weak).padding(.vertical, AmgiSpacing.xs)
                    }
                }
                if !missed.isEmpty {
                    Button(L("Study the \(L("\(missed.count) missed questions"))"), systemImage: "bolt") { onStudy(missed) }
                        .accessibilityIdentifier("practice.missed")
                }
            } header: {
                Text("How It Is Going", bundle: .module)
            } footer: {
                if !topics.isEmpty { Text("These topics still cost you the most points.", bundle: .module) }
            }
            .groupedRows()
        }
        let done = loaded.fromCards.filter { $0.exam.handedIn != nil }
        if !done.isEmpty {
            Section {
                ForEach(showsAllExams ? done : Array(done.prefix(4))) { row($0) }
                if done.count > 4, !showsAllExams { Button(L("Show All \(done.count)")) { showsAllExams = true } }
            } header: {
                Text("Exams I Took", bundle: .module)
            }
            .groupedRows()
        }
    }

    private func row(_ kept: KeptTry) -> some View {
        HStack(spacing: 0) {
            Button { onOpen(ExamRun(kept, in: subject)) } label: { TryRow(exam: kept.exam, title: kept.sheet?.name) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("practice.try")
            MoreMenu(for: kept.sheet?.name ?? TryRow.name(of: kept.exam)) { deleteButton(kept) }
        }
        .swipeActions(allowsFullSwipe: false) { deleteButton(kept) }
        .contextMenu { deleteButton(kept) }
    }

    private func deleteButton(_ kept: KeptTry) -> some View {
        Button(L("Delete"), systemImage: "trash", role: .destructive) { deleting = kept }
    }

    private var topicActions: TopicActions { TopicActions(deck: deck, solve: solve, read: onRead, study: onStudyDeck) }

    private func solve(_ exercise: Exercise) {
        do { onOpen(ExamRun(try store.files.begin(exercise, in: subject), in: subject)) } catch { store.error = error.localizedDescription }
    }

    private func delete(_ kept: KeptTry) {
        do { try store.files.delete(kept) } catch { store.error = error.localizedDescription }
        Task { await model.load(files, of: subject, in: store.files) }
    }
}

/// One way to practise. Without an action it says what is missing for it.
private struct PracticeTile: View {
    let title: String
    let symbol: String
    let text: String
    let action: (() -> Void)?

    @Environment(\.palette) private var palette

    var body: some View {
        Button { action?() } label: {
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                Image(systemName: symbol)
                    .amgiFont(.sectionHeading)
                    .foregroundStyle(action == nil ? palette.textTertiary : palette.accent)
                    .frame(minHeight: 32)
                    .accessibilityHidden(true)
                Text(title)
                    .amgiFont(.cardTitle)
                    .foregroundStyle(action == nil ? palette.textSecondary : palette.textPrimary)
                Text(text)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(AmgiSpacing.lg)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.card))
            .contentShape(.rect(cornerRadius: AmgiRadius.card))
        }
        .buttonStyle(.pressScale)
        .disabled(action == nil)
        .accessibilityElement(children: .combine)
    }
}

/// Of 100. Each bar is one exam or sheet.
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
