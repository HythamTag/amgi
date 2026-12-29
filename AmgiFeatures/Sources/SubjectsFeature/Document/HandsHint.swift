//
//  HandsHint.swift
//  SubjectsFeature
//

import Handwriting
import SwiftUI
import Theme

/// Says once what nothing on the page shows, and only when it is of use: what a
/// finger can do with handwriting, how typed words are changed, and the quick
/// way to undo. Who has done it already never sees it, and there is one hint at
/// a time.
struct HandsHint: ViewModifier {
    private enum Hint { case hands, change, taps }

    let model: DocumentModel

    @State private var isTime = false
    /// One is enough until the document is opened again.
    @State private var isDone = false
    @AppStorage(DocumentModel.Keys.hands) private var knowsHands = false
    @AppStorage(DocumentModel.Keys.change) private var knowsChange = false
    @AppStorage(WritingTools.Keys.knowsTaps) private var knowsTaps = false
    @AppStorage(WritingTools.Keys.tapsUndo) private var tapsUndo = true

    private var hint: Hint? {
        // A map has a hint of its own.
        guard isTime, !isDone, model.mode == .write, !model.isLooping, model.found == nil, model.large == nil, model.map == nil else { return nil }
        // A finger that draws can't hold anything.
        if !knowsHands, !model.tools.allowsFinger { return .hands }
        if !knowsChange, model.index.items.contains(where: { $0.writing != nil }) { return .change }
        return !knowsTaps && tapsUndo && model.tools.undoCount >= 3 ? .taps : nil
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let hint {
                    DocumentHint(text(of: hint)) {
                        Button(L("Got It")) { close(hint) }
                    }
                    .accessibilityIdentifier("hands.hint")
                }
            }
            .task(id: model.hasWritten) {
                guard model.hasWritten, !knowsHands || !knowsChange || !knowsTaps else { return }
                if await model.tools.rests() { isTime = true }
            }
    }

    private func text(of hint: Hint) -> String {
        switch hint {
        case .hands: L("Hold your writing with a finger to move it. Hold an empty spot and drag to choose more.")
        case .change: L("Something wrong? Tap the typed words with the pencil. Your own writing comes back, and you can change it.")
        case .taps: L("Quicker: tap with two fingers to undo, and with three to bring it back.")
        }
    }

    private func close(_ hint: Hint) {
        isDone = true
        switch hint {
        case .hands: knowsHands = true
        case .change: knowsChange = true
        case .taps: knowsTaps = true
        }
    }
}
