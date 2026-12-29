//
//  ExerciseTopics.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import Foundation
import SwiftUI
import Theme
import UI

/// One exercise of an old exam.
struct Exercise: Identifiable, Hashable, Sendable {
    let file: SubjectFile
    let title: String
    let page: Int
    let points: Double?

    var id: String { "\(file.id)#\(title)" }
}

/// Exercises of several sheets that are about the same: exams ask the same
/// things again and again.
struct ExerciseTopic: Identifiable, Hashable, Sendable {
    let words: Set<String>
    let name: String
    let exercises: [Exercise]

    var id: Set<String> { words }

    /// “Localisation and SLAM” is also about “SLAM”.
    func isPart(of name: String) -> Bool { words.isSubset(of: ExamTry.topicWords(name)) }

    /// Those that come most often first. What is on one sheet only is no topic.
    static func all(in sheets: [(file: SubjectFile, outline: ExamOutline)]) -> [ExerciseTopic] {
        let exercises = sheets.flatMap { sheet in
            sheet.outline.exercises.map { Exercise(file: sheet.file, title: $0.title, page: $0.page, points: $0.points) }
        }
        let named = exercises.compactMap { one in
            ExamTry.Question(title: one.title, points: 0).about.map { (words: ExamTry.topicWords($0), name: $0, exercise: one) }
        }
        let groups = Dictionary(grouping: named.filter { !$0.words.isEmpty }, by: \.words).filter { Set($0.value.map(\.exercise.file.id)).count > 1 }
        // An exercise about two things is found under both.
        return groups.filter { group in !groups.keys.contains { $0.isStrictSubset(of: group.key) } }.map { words, same in
            ExerciseTopic(
                words: words, name: ExamTry.commonName(same.map(\.name)),
                exercises: named.filter { words.isSubset(of: $0.words) }.map(\.exercise)
            )
        }
        .sorted { ($1.exercises.count, $0.name) < ($0.exercises.count, $1.name) }
    }
}

extension PracticeModel.Loaded {
    /// The last time that someone solved it and looked at the answer.
    func result(of exercise: Exercise) -> ExamTry.Question? {
        (bySheet[exercise.file.id] ?? []).lazy.flatMap(\.exam.questions).first { $0.title == exercise.title && $0.got != nil }
    }
}

extension SubjectFiles {
    /// Only this exercise, on a clean copy and without a clock. One that was
    /// begun goes on.
    func begin(_ exercise: Exercise, in subject: Subject) throws -> KeptTry {
        let file = exercise.file
        if let open = tries(of: file, in: subject).first(where: { $0.exam.part == exercise.title && $0.exam.handedIn == nil }) { return open }
        let sheets = ExamSheets(contents(of: subject).documents)
        let exam = ExamTry(
            minutes: nil, questions: [.init(title: exercise.title, page: exercise.page, points: exercise.points ?? 5)],
            solution: (sheets.solution(for: file) ?? (sheets.showsAnswers(file) ? file : nil))?.id, answers: sheets.paper(for: file)?.id,
            part: exercise.title
        )
        let kept = KeptTry(place: newPlace(for: exam, on: file, in: subject), exam: exam, sheet: file)
        try kept.place.save(exam)
        return kept
    }
}

/// The exercises of all sheets, by what they are about.
struct PracticeTopics: View {
    let model: PracticeModel
    let topics: [ExerciseTopic]
    let onChoose: (ExerciseTopic) -> Void

    var body: some View {
        Section {
            ForEach(topics) { topic in
                Button { onChoose(topic) } label: { TopicRow(model: model, topic: topic) }
                    .accessibilityIdentifier("practice.topic")
            }
        } footer: {
            Text("Exams ask the same things again and again. Choose what is still hard, and solve only that from all of them.", bundle: .module)
        }
        .groupedRows()
    }
}

/// One thing that exams ask about, and how it went so far.
struct TopicRow: View {
    let model: PracticeModel
    let topic: ExerciseTopic

    @Environment(\.palette) private var palette

    var body: some View {
        let results = topic.exercises.compactMap { model.loaded?.result(of: $0) }, count = topic.exercises.count
        let got = results.reduce(0) { $0 + ($1.got ?? 0) }, points = results.reduce(0) { $0 + $1.points }
        StudyRow(
            title: topic.name, detail: results.isEmpty ? L("\(count) exercises") : L("\(results.count) of \(count) solved"),
            symbol: results.isEmpty ? "square.stack" : "square.stack.fill"
        ) {
            if points > 0 { PercentText(percent: Int((got / points * 100).rounded())) }
            Image(systemName: "chevron.forward")
                .imageScale(.small)
                .foregroundStyle(palette.textTertiary)
                .accessibilityHidden(true)
        }
    }
}

/// A result, in the colour that says how good it is.
struct PercentText: View {
    let percent: Int

    @Environment(\.palette) private var palette

    var body: some View {
        Text(verbatim: "\(percent) %")
            .amgiFont(.bodyEmphasis, .monospacedDigits)
            .foregroundStyle(percent < 50 ? palette.warning : palette.positive)
    }
}

/// What can be done about a topic.
struct TopicActions {
    /// Of the folder.
    let deck: DeckTreeNode?
    let solve: (Exercise) -> Void
    /// `nil` where someone comes from the lecture.
    let read: ((SubjectFile) -> Void)?
    let study: (DeckID) -> Void

    /// The cards about it, the ones nearest to the top.
    func cards(about topic: ExerciseTopic) -> DeckTreeNode? {
        var level = deck?.children ?? []
        while !level.isEmpty {
            if let found = level.first(where: { topic.isPart(of: $0.name) }) { return found }
            level = level.flatMap(\.children)
        }
        return nil
    }
}

/// The exercises about one thing. A tap starts one, without a clock.
struct TopicExercises: View {
    let model: PracticeModel
    let topic: ExerciseTopic
    let actions: TopicActions

    var body: some View {
        let lectures = (actions.read == nil ? [] : model.loaded?.lectures ?? []).filter { topic.isPart(of: $0.name) }.prefix(3)
        let cards = actions.cards(about: topic)
        List {
            if !lectures.isEmpty || cards != nil {
                Section {
                    ForEach(lectures) { lecture in
                        Button(lecture.name, systemImage: "book") { actions.read?(lecture) }
                            .accessibilityIdentifier("practice.lecture")
                    }
                    if let cards {
                        Button(L("Study the Cards"), systemImage: "bolt") { actions.study(cards.id) }
                            .accessibilityIdentifier("practice.cards")
                    }
                } header: {
                    Text("Learn It Again", bundle: .module)
                }
                .groupedRows()
            }
            Section {
                ForEach(topic.exercises) { exercise in
                    Button { actions.solve(exercise) } label: { ExerciseRow(model: model, exercise: exercise) }
                        .accessibilityIdentifier("practice.exercise")
                }
            } header: {
                Text("Exercises", bundle: .module)
            } footer: {
                Text("A tap opens only this exercise on a clean copy, without a clock. Then you compare it with the solution.", bundle: .module)
            }
            .groupedRows()
        }
        .groupedPage()
        .navigationTitle(topic.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ExerciseRow: View {
    let model: PracticeModel
    let exercise: Exercise

    @Environment(\.palette) private var palette

    var body: some View {
        let result = model.loaded?.result(of: exercise)
        StudyRow(title: exercise.file.name, detail: exercise.title, symbol: result == nil ? "doc.text" : "doc.text.fill") {
            if let result, let got = result.got, result.points > 0 {
                PercentText(percent: Int((got / result.points * 100).rounded()))
            } else if let points = exercise.points {
                Text(points.pointsText).amgiFont(.caption, .monospacedDigits).foregroundStyle(palette.textSecondary)
            }
        }
    }
}
