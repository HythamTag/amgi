//
//  LectureStudying.swift
//  SubjectsFeature
//

import AnkiKit
import SwiftUI

extension View {
    /// “Study This Lecture…” over the lecture that is open.
    func studies(
        _ model: DocumentModel, isShown: Binding<Bool>, onWatch: @escaping (LectureVideo) -> Void, onStudy: ((DeckID) -> Void)?
    ) -> some View {
        modifier(LectureStudying(model: model, isShown: isShown, onWatch: onWatch, onStudy: onStudy))
    }
}

private struct LectureStudying: ViewModifier {
    let model: DocumentModel
    @Binding var isShown: Bool
    let onWatch: (LectureVideo) -> Void
    let onStudy: ((DeckID) -> Void)?

    /// Only one thing can cover the screen, so it waits until the sheet is
    /// gone.
    @State private var next: (() -> Void)?
    @State private var solved: SubjectFile?
    @State private var run: ExamRun?
    @State private var error: String?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isShown, onDismiss: goOn) {
                if let maps = model.maps {
                    LectureStudySheet(file: model.file, subject: maps.subject, files: maps.files, actions: .init(
                        watch: { video in next = { onWatch(video) } }, study: onStudy.map { study in { deck in next = { study(deck) } } },
                        test: { test in next = { model.start(test) } }, solve: { sheet in next = { solved = sheet } },
                        begin: { exercise in next = { begin(exercise, maps) } }
                    ))
                }
            }
            .sheet(item: $solved, onDismiss: goOn) { sheet in
                if let maps = model.maps {
                    ExamStartSheet(file: sheet, subject: maps.subject, files: maps.files) { new in next = { run = new } }
                }
            }
            .fullScreenCover(item: $run) { run in
                if let maps = model.maps, let sheet = run.sheet { SheetExamView(run: run, files: maps.files, sheet: sheet) { self.run = nil } }
            }
            .subjectError($error)
    }

    private func goOn() {
        let work = next
        next = nil
        work?()
    }

    private func begin(_ exercise: Exercise, _ maps: SubjectMaps) {
        do { run = ExamRun(try maps.files.begin(exercise, in: maps.subject), in: maps.subject) } catch { self.error = error.localizedDescription }
    }
}

extension DocumentModel {
    /// A lecture, and not a sheet to solve or something of one's own.
    var canBeStudied: Bool { document != nil && !isNotebook && !isLocked && maps != nil && file.isLecture }
}

extension SubjectFile {
    var isLecture: Bool { kind == nil && folder != SubjectFiles.oldVersionsFolder && ExamSheets([self]).sheets.isEmpty }
}
