//
//  TemplateEditorTypes.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import AnkiKit
import Foundation
import Theme

/// Sheet payload identifying which notetype/template the editor should open.
struct TemplateEditorTarget: Identifiable {
    let id: NotetypeID
    let initialTemplateIndex: Int
}

/// Where the editor was launched from. Affects toolbar copy and whether the
/// user can pick a different card template inside the editor.
package enum TemplateEditorMode {
    case manager
    case currentCard

    var allowsTemplateSelection: Bool {
        switch self {
        case .manager:
            return true
        case .currentCard:
            return false
        }
    }
}

/// The part of a template that is being edited.
enum TemplateEditorTab: CaseIterable {
    case front
    case back
    case css

    var label: String {
        switch self {
        case .front: L("Front")
        case .back: L("Back")
        case .css: "CSS"
        }
    }

    /// Text that is slow to type on a touch keyboard.
    var snippets: [String] {
        switch self {
        case .front: ["<br>", "<div></div>", "{{cloze:}}", "{{type:}}"]
        case .back: ["{{FrontSide}}", "<hr id=answer>", "<br>", "<div></div>", "{{cloze:}}"]
        case .css: ["{", "}", ":", ";", ".", "#"]
        }
    }
}
