//
//  ItemMenu.swift
//  SubjectsFeature
//

import Handwriting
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
        elements += formulas
        if let source = item.source {
            elements.append(UIAction(title: L("Show the Slide"), image: UIImage(systemName: "doc.text.magnifyingglass")) { _ in
                model.wish = .source(source)
            })
        }
        elements.append(UIAction(title: L("Make a Card"), image: UIImage(systemName: "rectangle.stack.badge.plus")) { _ in
            model.wish = .card(item)
        })
        if item.writing != nil {
            elements.append(UIAction(title: L("Back to My Writing"), image: UIImage(systemName: "scribble")) { _ in model.bringBackWriting(of: item) })
        }
        if let text = item.text {
            elements.append(UIMenu(title: L("Letters"), image: UIImage(systemName: "textformat"), children: LettersMenu.elements(
                font: text.font, size: text.size
            ) { font, size in
                var new = item
                new.text?.font = font ?? text.font
                new.text?.size = size ?? text.size
                model.change(new)
            }))
        }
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

    /// Those among the words, each one with its picture.
    private var formulas: [UIMenuElement] {
        guard let text = item.text else { return [] }
        var actions: [UIAction] = []
        for (number, line) in text.lines.enumerated() {
            var end = 0
            for part in line.parts {
                end += part.text.utf16.count
                guard let formula = part.formula else { continue }
                let place = TypedText.Place(line: number, offset: end)
                let size = CGSize(width: formula.size.width * 0.6, height: formula.size.height * 0.6)
                let picture = FormulaPictures.shared.picture(at: model.folder.url.appending(path: formula.file), size: size, colour: .label, pixels: 3)
                actions.append(UIAction(title: L("Change Formula…"), subtitle: String(formula.tex.prefix(40)), image: size.width < 90 ? picture : nil) { _ in
                    model.wish = .formulaInWords(item, place, old: formula)
                })
            }
        }
        guard actions.count > 1 else { return actions }
        return [UIMenu(title: L("Change Formula…"), image: UIImage(systemName: "function"), children: actions)]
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
