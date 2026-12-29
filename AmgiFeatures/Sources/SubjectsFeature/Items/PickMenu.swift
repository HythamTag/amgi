//
//  PickMenu.swift
//  SubjectsFeature
//

import Handwriting
import Theme
import UIKit

/// What someone can do with everything in the frame.
@MainActor
struct PickMenu {
    let picked: Picked
    let model: DocumentModel

    var elements: [UIMenuElement] {
        ChosenMenu(
            piece: Piece(page: picked.page, rect: picked.area ?? picked.rect), model: model, hasPrint: picked.area != nil,
            change: picked.ink.isEmpty ? nil : UIAction(title: L("Turn Into Type"), image: UIImage(systemName: WritingSign.type)) { _ in
                model.wish = .type(picked)
            },
            onCard: { model.wish = .cardOf(picked) }, onCopy: { model.copy(picked) }, colours: colours,
            onDuplicate: { model.duplicate(picked) }, onDelete: { model.delete(picked) }
        ).elements
    }

    /// Typed words have four of them, so writing gets the nearest four too when
    /// both are in the frame.
    private var colours: [UIAction] {
        let words: [PenColour: WordTint] = [.black: .black, .blue: .blue, .red: .red, .green: .green]
        return PenColour.inks.filter { picked.items.isEmpty || words[$0] != nil }.map { colour in
            UIAction(title: colour.name, image: Self.dot(colour)) { _ in
                model.colour(picked, colour, words: (words[colour] ?? .black).rawValue)
            }
        }
    }

    private static func dot(_ colour: PenColour) -> UIImage? {
        UIImage(systemName: "circle.fill")?.withTintColor(UIColor(amgiHex: colour.hex) ?? .label, renderingMode: .alwaysOriginal)
    }
}
