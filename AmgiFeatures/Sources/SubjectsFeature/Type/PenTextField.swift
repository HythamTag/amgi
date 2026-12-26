//
//  PenTextField.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import SwiftUI
import Theme
import UI

/// Paper to write on, and below it what the readers see in that. Rows of a
/// form.
struct PenTextField: View {
    let pen: PenText
    let tools: WritingTools
    let height: CGFloat

    var body: some View {
        PaperCanvas(drawing: pen.ink, tools: tools, width: DerivationPanel.paperWidth) { pen.changed($0) }
            // The paper reads its ink once.
            .id(ObjectIdentifier(pen))
            .frame(height: height)
            .clipShape(.rect(cornerRadius: AmgiRadius.small))
        if !pen.isEmpty {
            Toggle(L("Turn Into Type"), isOn: Binding(get: { pen.isTyped }, set: { pen.setTyped($0) }))
                .accessibilityIdentifier("pen.type")
            if pen.isTyped { PenTextResult(pen: pen) }
        }
    }
}
