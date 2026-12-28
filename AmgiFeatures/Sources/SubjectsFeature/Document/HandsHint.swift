//
//  HandsHint.swift
//  SubjectsFeature
//

import Handwriting
import SwiftUI
import Theme

/// Says once what a finger can do with handwriting. Nothing on the page shows
/// it, and who has done it already never sees it.
struct HandsHint: ViewModifier {
    let model: DocumentModel

    @State private var isTime = false
    @AppStorage(DocumentModel.Keys.hands) private var knows = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if isTime, !knows, model.mode == .write, !model.isLooping, model.found == nil, model.large == nil {
                    DocumentHint(L("Hold your writing with a finger to move it. Hold an empty spot and drag to choose more.")) {
                        Button(L("Got It")) { knows = true }
                    }
                    .accessibilityIdentifier("hands.hint")
                }
            }
            .task(id: model.hasWritten) {
                // A map has a hint of its own, and a finger that draws can't
                // hold anything.
                guard model.hasWritten, !knows, model.map == nil, !model.tools.allowsFinger else { return }
                if await model.tools.rests() { isTime = true }
            }
    }
}
