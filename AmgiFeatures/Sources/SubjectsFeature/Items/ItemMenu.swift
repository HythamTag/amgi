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
        ChosenMenu(
            piece: Piece(page: item.page, rect: item.shownRect), model: model, change: edit, back: back,
            onCard: { model.wish = .card(item) }, onCopy: { model.copy(item) }, colours: colours, own: own,
            onDuplicate: { model.duplicate(item) }, onDelete: { model.delete(item) }
        ).elements
    }

    private var edit: UIAction? {
        if case .picture = item.content { return nil }
        return UIAction(title: L("Edit"), image: UIImage(systemName: "pencil")) { _ in onEdit() }
    }

    private var back: UIAction? {
        guard item.writing != nil else { return nil }
        return UIAction(title: L("Back to My Writing"), image: UIImage(systemName: WritingSign.back)) { _ in model.bringBackWriting(of: item) }
    }

    private var own: [UIMenuElement] {
        var elements = formulas
        if let text = item.text {
            elements.append(UIMenu(title: L("Letters"), image: UIImage(systemName: WritingSign.letters), children: LettersMenu.elements(
                font: text.font, size: text.size
            ) { font, size in
                var new = item
                new.text?.font = font ?? text.font
                new.text?.size = size ?? text.size
                model.change(new)
            }))
        }
        if let source = item.source {
            elements.append(UIAction(title: L("Show the Slide"), image: UIImage(systemName: "doc.text.magnifyingglass")) { _ in
                model.wish = .source(source)
            })
        }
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
