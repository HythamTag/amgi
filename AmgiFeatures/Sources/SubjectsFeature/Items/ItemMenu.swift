//
//  ItemMenu.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// What someone can do with the chosen item.
@MainActor
struct ItemMenu {
    let item: PageItem
    let model: DocumentModel
    let onEdit: () -> Void

    var elements: [UIMenuElement] {
        var elements: [UIMenuElement] = []
        if case .picture = item.content {} else {
            elements.append(UIAction(title: L("Edit"), image: UIImage(systemName: "pencil")) { _ in onEdit() })
        }
        if let source = item.source {
            elements.append(UIAction(title: L("Show the Slide"), image: UIImage(systemName: "doc.text.magnifyingglass")) { _ in
                model.wish = .source(source)
            })
        }
        elements.append(UIAction(title: L("Make a Card"), image: UIImage(systemName: "rectangle.stack.badge.plus")) { _ in
            model.wish = .card(item)
        })
        if !colours.isEmpty {
            elements.append(UIMenu(title: L("Colour"), image: UIImage(systemName: "paintpalette"), children: colours))
        }
        elements += [
            UIAction(title: L("Copy"), image: UIImage(systemName: "doc.on.doc")) { _ in model.copy(item) },
            UIAction(title: L("Duplicate"), image: UIImage(systemName: "plus.square.on.square")) { _ in model.duplicate(item) },
            UIAction(title: L("Delete"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in model.delete(item) },
        ]
        return elements
    }

    private var colours: [UIAction] {
        switch item.content {
        case .text: WordTint.allCases.map { tint in
            choice(tint.label, isChosen: (item.colour ?? WordTint.black.rawValue) == tint.rawValue, colour: tint.rawValue)
        }
        case .note: zip(PaperTint.notes, [L("Yellow"), L("Blue"), L("Green"), L("Pink"), L("Orange")]).map { tint, name in
            choice(name, isChosen: item.noteTint == tint, colour: tint.hex)
        }
        case .formula, .picture: []
        }
    }

    private func choice(_ name: String, isChosen: Bool, colour: String) -> UIAction {
        UIAction(title: name, state: isChosen ? .on : .off) { _ in
            var new = item
            new.colour = colour
            model.change(new)
        }
    }
}

private extension WordTint {
    var label: String {
        switch self {
        case .black: L("Black")
        case .blue: L("Blue")
        case .red: L("Red")
        case .green: L("Green")
        }
    }
}
