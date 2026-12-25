//
//  ExamPointsSheet.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// All questions with their points. What the app read from the sheet can be
/// corrected here.
struct ExamPointsSheet: View {
    let run: ExamRun

    @State private var changed: ExamTry.Question?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(run.exam.questions) { question in
                        Button {
                            run.go(to: run.exam.questions.firstIndex { $0.id == question.id } ?? 0)
                            dismiss()
                        } label: { row(question) }
                            .swipeActions(allowsFullSwipe: false) {
                                if run.sheet != nil {
                                    Button(L("Delete"), systemImage: "trash", role: .destructive) { run.remove([question.id]) }
                                    Button(L("Change"), systemImage: "pencil") { changed = question }
                                }
                            }
                            .contextMenu {
                                if run.sheet != nil {
                                    Button(L("Change…"), systemImage: "pencil") { changed = question }
                                    Button(L("Delete"), systemImage: "trash", role: .destructive) { run.remove([question.id]) }
                                }
                            }
                    }
                    if run.sheet != nil {
                        Button(L("Add a Question"), systemImage: "plus") { run.addQuestion() }
                            .accessibilityIdentifier("exam.points.add")
                    }
                } footer: {
                    if run.sheet != nil { Text("Press and hold a question to change its name or what it is worth.", bundle: .module) }
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("\(run.exam.got.points) of \(run.exam.points.points) points"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
            .sheet(item: $changed) { QuestionSheet(run: run, question: $0) }
        }
    }

    private func row(_ question: ExamTry.Question) -> some View {
        HStack {
            Text(question.title).foregroundStyle(palette.textPrimary).lineLimit(2)
            Spacer(minLength: AmgiSpacing.md)
            Text("\(question.got.map(\.points) ?? "–") of \(question.points.points)", bundle: .module)
                .monospacedDigit()
                .foregroundStyle(question.isMissed ? palette.warning : palette.textSecondary)
        }
        .amgiFont(.body)
        .contentShape(.rect)
    }
}

private struct QuestionSheet: View {
    let run: ExamRun
    let question: ExamTry.Question

    @State private var title: String
    @State private var points: Double
    @Environment(\.dismiss) private var dismiss

    init(run: ExamRun, question: ExamTry.Question) {
        self.run = run
        self.question = question
        _title = State(initialValue: question.title)
        _points = State(initialValue: question.points)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(L("Name"), text: $title)
                Stepper(value: $points, in: 0.5...200, step: 0.5) {
                    LabeledContent(L("Points")) { Text(points.points).monospacedDigit() }
                }
            }
            .navigationTitle(L("Question"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) {
                        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !name.isEmpty { run.rename(question.id, to: name) }
                        run.setPoints(points, of: question.id)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
