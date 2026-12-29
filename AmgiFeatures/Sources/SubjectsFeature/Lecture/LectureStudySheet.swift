//
//  LectureStudySheet.swift
//  SubjectsFeature
//

import AnkiKit
import SwiftUI
import Theme
import UI

/// One place for one lecture: go on reading, watch it, its cards, what can be
/// tested from memory, and its exercises. What there isn't is not shown.
struct LectureStudySheet: View {
    struct Actions {
        /// `nil` while it is open behind this sheet.
        var read: (() -> Void)?
        let watch: (LectureVideo) -> Void
        /// `nil` where a round of cards can't start.
        var study: ((DeckID) -> Void)?
        let test: (SelfTest) -> Void
        let solve: (SubjectFile) -> Void
        let begin: (Exercise) -> Void
    }

    private let actions: Actions

    @State private var model: LectureStudyModel
    @State private var topic: ExerciseTopic?
    @Environment(\.dismiss) private var dismiss

    init(file: SubjectFile, subject: Subject, files: SubjectFiles, actions: Actions) {
        self.actions = actions
        _model = State(initialValue: LectureStudyModel(file: file, subject: subject, files: files))
    }

    var body: some View {
        NavigationStack {
            List {
                if let read = actions.read { reading(read) }
                if !model.videos.isEmpty { watching }
                if let deck = model.deck, let study = actions.study { cards(deck, study) }
                if !model.tests.isEmpty { fromMemory }
                if !model.sheets.isEmpty || !model.topics.isEmpty { exercises }
            }
            .groupedPage()
            .overlay {
                if model.isEmpty, actions.read == nil {
                    ContentUnavailableView(
                        L("Nothing to study here yet"), systemImage: "tray",
                        description: Text("Cards, videos, worksheets and maps with the name of this lecture come here by themselves.", bundle: .module)
                    )
                }
            }
            .navigationTitle(model.file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("Close"), systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).accessibilityIdentifier("lecture.close")
                }
            }
            .navigationDestination(item: $topic) { topic in
                TopicExercises(model: model.practice, topic: topic, actions: .init(deck: nil, solve: begin, read: nil, study: { _ in }))
            }
        }
        .task { await model.load(isOpen: actions.read == nil) }
    }

    /// Only one thing can cover the screen, so what comes next waits until this
    /// is gone.
    private func leave(for next: () -> Void) {
        next()
        dismiss()
    }

    private func begin(_ exercise: Exercise) { leave { actions.begin(exercise) } }

    private func reading(_ read: @escaping () -> Void) -> some View {
        Section {
            Button { leave(for: read) } label: {
                StudyRow(
                    title: model.page > 0 ? L("Go On Reading") : L("Read"),
                    detail: model.page > 0 ? L("You were on page \(model.page + 1)") : L("From the first page"), symbol: "book"
                ) { PlayMark() }
            }
            .accessibilityIdentifier("lecture.read")
        }
        .groupedRows()
    }

    private var watching: some View {
        Section {
            ForEach(model.videos) { video in
                Button { leave { actions.watch(video) } } label: {
                    StudyRow(
                        title: video.title, detail: (model.notes.videos[video.name] ?? .init()).watched, symbol: video.isLink ? "link" : "play.rectangle"
                    ) { PlayMark() }
                }
                .accessibilityIdentifier("lecture.video")
            }
        } header: {
            Text("Watch the Lecture", bundle: .module)
        }
        .groupedRows()
    }

    private func cards(_ deck: DeckTreeNode, _ study: @escaping (DeckID) -> Void) -> some View {
        Section {
            Button { leave { study(deck.id) } } label: {
                StudyRow(title: deck.title, detail: deck.counts.total > 0 ? L("\(deck.counts.total) cards today") : L("Done for today"), symbol: "rectangle.stack") {
                    PlayMark()
                }
            }
            .accessibilityIdentifier("lecture.cards")
        } header: {
            Text("Study the Cards", bundle: .module)
        }
        .groupedRows()
    }

    private var fromMemory: some View {
        Section {
            ForEach(model.tests) { test in
                Button { leave { actions.test(test) } } label: { SelfTestRow(test: test) }
                    .accessibilityIdentifier("lecture.test")
            }
        } header: {
            Text("From Memory", bundle: .module)
        }
        .groupedRows()
    }

    private var exercises: some View {
        Section {
            if let loaded = model.practice.loaded {
                ForEach(model.sheets) { sheet in
                    Button { leave { actions.solve(sheet) } } label: { SheetRow(file: sheet, loaded: loaded) }
                        .accessibilityIdentifier("lecture.sheet")
                }
            }
            ForEach(model.topics) { found in
                Button { topic = found } label: { TopicRow(model: model.practice, topic: found) }
                    .accessibilityIdentifier("lecture.topic")
            }
        } header: {
            Text("Exercises", bundle: .module)
        }
        .groupedRows()
    }
}
