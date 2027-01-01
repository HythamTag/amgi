//
//  MessageHost.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme
import UI

extension View {
    /// Says what was done, with Undo, and what went wrong. Above it the app
    /// asks which formula was meant in one of these files.
    func says(_ message: DocumentMessage, about files: [DocumentModel], above room: CGFloat) -> some View {
        modifier(MessageHost(message: message, files: files, room: room))
    }
}

private struct MessageHost: ViewModifier {
    @Bindable var message: DocumentMessage
    let files: [DocumentModel]
    /// Of the pens, or of the bar of a map.
    let room: CGFloat

    func body(content: Content) -> some View {
        content
            .subjectError($message.error)
            .overlay(alignment: .bottom) {
                VStack(spacing: AmgiSpacing.sm) {
                    if files.allSatisfy({ $0.preview.shown == nil }),
                       let file = files.first(where: { $0.questions.question != nil }) {
                        FormulaQuestionBar(questions: file.questions)
                    }
                    FeedbackToast(
                        feedback: message.text, onUndo: message.undo.map { undo in { message.text = nil; undo() } }, onDismiss: { message.text = nil }
                    )
                }
                .padding(.bottom, room)
            }
            .animation(AmgiMotion.momentum, value: message.text)
            .task(id: message.id) {
                guard message.text != nil else { return }
                try? await Task.sleep(for: .seconds(message.undo == nil ? 3 : 6))
                if !Task.isCancelled { message.text = nil }
            }
    }
}
