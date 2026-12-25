//
//  PlannedExam.swift
//  SubjectsFeature
//

import AnkiKit
import SwiftUI

/// A practice exam of the plan, with the file it is about.
struct PlannedExam: Identifiable {
    let task: PlanTask
    let file: SubjectFile
    let subject: Subject

    var id: UUID { task.id }
}

extension FolderStore {
    /// `nil` when the task is something else, or has no file.
    func plannedExam(_ task: PlanTask) throws -> PlannedExam? {
        guard task.kind == .exam, let source = task.source else { return nil }
        guard let (subject, file) = files.find(source, in: places) else { throw SubjectFileError.gone(source.name) }
        // A notebook has no sheet that could be copied.
        return file.kind == nil ? PlannedExam(task: task, file: file, subject: subject) : nil
    }
}

extension View {
    /// Clock and clean copy first, then the exam. Once it is handed in, the
    /// task is done.
    func plannedExam(_ exam: Binding<PlannedExam?>, store: FolderStore, onStudy: @escaping (DeckID) -> Void) -> some View {
        modifier(PlannedExamCover(planned: exam, store: store, onStudy: onStudy))
    }
}

private struct PlannedExamCover: ViewModifier {
    @Binding var planned: PlannedExam?
    let store: FolderStore
    let onStudy: (DeckID) -> Void

    @State private var run: ExamRun?
    /// What waits until the sheet is gone, and which task it is for.
    @State private var next: ExamRun?
    @State private var task: PlanTask?
    @State private var last: ExamRun?

    func body(content: Content) -> some View {
        content
            .sheet(item: $planned, onDismiss: start) { exam in
                ExamStartSheet(file: exam.file, subject: exam.subject, files: store.files) { run in
                    next = run
                    task = exam.task
                }
            }
            .examCover($run, files: store.files, onClose: finish, onStudy: onStudy)
    }

    private func start() {
        run = next
        last = next
        next = nil
    }

    private func finish() {
        guard let task, last?.isHandedIn == true, let now = store.plan.plan.tasks.first(where: { $0.id == task.id }), now.done == nil else { return }
        store.plan.toggle(now)
        self.task = nil
    }
}
