//
//  SolveAgain.swift
//  SubjectsFeature
//

import SwiftUI

extension View {
    /// The sheet that is open, on clean pages in front of it. Every try is
    /// kept, and so is what is written on the sheet itself.
    func solves(_ model: DocumentModel, isShown: Binding<Bool>) -> some View { modifier(Solving(model: model, isShown: isShown)) }
}

private struct Solving: ViewModifier {
    let model: DocumentModel
    @Binding var isShown: Bool

    /// Only one thing can cover the screen, so it waits until the sheet is
    /// gone.
    @State private var ready: ExamRun?
    @State private var run: ExamRun?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isShown, onDismiss: start) {
                if let maps = model.maps {
                    ExamStartSheet(file: model.file, subject: maps.subject, files: maps.files) { ready = $0 }
                }
            }
            .fullScreenCover(item: $run) { run in
                if let maps = model.maps { SheetExamView(run: run, files: maps.files, sheet: model.file) { self.run = nil } }
            }
    }

    private func start() {
        run = ready
        ready = nil
    }
}

extension DocumentModel {
    /// An exam or a worksheet, by its name. Slides are not solved.
    var canBeSolved: Bool { document != nil && !isLocked && maps != nil && !ExamSheets([file]).sheets.isEmpty }
}
