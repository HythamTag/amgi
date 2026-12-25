//
//  AfterExamSheet.swift
//  SubjectsFeature
//

import DecksFeature
import SwiftUI
import Theme
import UI

/// What was asked, and what happens with the subject now.
struct AfterExamSheet: View {
    private enum Choice: CaseIterable, Identifiable {
        case putAway, fresh, again

        var id: Self { self }

        var title: String {
            switch self {
            case .putAway: L("Put it away")
            case .fresh: L("Keep it fresh")
            case .again: L("Learn it for another exam")
            }
        }

        var text: String {
            switch self {
            case .putAway: L("No cards come any more. Everything stays, and you can bring it back.")
            case .fresh: L("At most \(AfterExam.freshCards) cards a day, and nothing new.")
            case .again: L("The plan starts with what you know now.")
            }
        }
    }

    let subject: Subject
    let exam: Date
    let store: FolderStore
    /// Opens the notebook once the sheet is gone.
    let onWrite: (SubjectFile) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var choice = Choice.putAway
    @State private var next = Calendar.current.date(byAdding: .month, value: 6, to: .now) ?? .now
    @State private var isSaving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button(L("Write Down What Was Asked…"), systemImage: "pencil.and.scribble", action: write)
                        .accessibilityIdentifier("afterExam.write")
                } footer: {
                    Text("It becomes a notebook in the folder. It helps for a second try, and for others.", bundle: .module)
                }
                .groupedRows()
                Section(L("And the subject?")) {
                    ForEach(Choice.allCases) { row($0) }
                    if choice == .again {
                        DatePicker(L("Next exam"), selection: $next, in: Date.now...)
                    }
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("How Was \(subject.name)?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Decide Later")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { Task { await save() } }
                        .disabled(isSaving)
                        .accessibilityIdentifier("afterExam.done")
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .subjectError($error)
    }

    private func row(_ option: Choice) -> some View {
        Button { choice = option } label: {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: choice == option ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(choice == option ? palette.accent : palette.textTertiary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(option.title).foregroundStyle(palette.textPrimary)
                    Text(option.text)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(choice == option ? .isSelected : [])
        .accessibilityIdentifier("afterExam.\(option)")
    }

    /// The question about the subject waits on Home.
    private func write() {
        do {
            let name = L("Asked in the exam, \(exam.formatted(date: .abbreviated, time: .omitted))")
            let files = store.files
            let there = files.contents(of: subject).notebooks.first { $0.name == name }
            onWrite(try there ?? files.createNotebook(name, in: subject))
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            switch choice {
            case .putAway: await store.putAway(subject)
            case .fresh:
                if let deck = await store.deck(of: subject) { try await AfterExam().keepFresh(deck) }
                store.change(subject) { $0.lastExam = exam }
            case .again:
                store.change(subject) {
                    $0.lastExam = exam
                    $0.examDate = next
                }
                if let deck = await store.deck(of: subject) { try await AfterExam().learnAgain(deck, until: next) }
            }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
