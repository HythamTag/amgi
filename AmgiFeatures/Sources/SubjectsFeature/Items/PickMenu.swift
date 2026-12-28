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
        var elements: [UIMenuElement] = [
            UIAction(title: L("Copy"), image: UIImage(systemName: "doc.on.doc")) { _ in model.copy(picked) },
            UIMenu(title: L("Colour"), image: UIImage(systemName: "paintpalette"), children: colours),
        ]
        if !picked.ink.isEmpty {
            elements.append(UIAction(title: L("Turn Into Type"), image: UIImage(systemName: "textformat")) { _ in model.wish = .type(picked) })
        }
        elements += [
            UIAction(title: L("New Card…"), image: UIImage(systemName: "rectangle.stack.badge.plus")) { _ in model.wish = .cardOf(picked) },
            UIAction(title: L("Duplicate"), image: UIImage(systemName: "plus.square.on.square")) { _ in model.duplicate(picked) },
            UIAction(title: L("Delete"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in model.delete(picked) },
        ]
        return elements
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
