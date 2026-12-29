//
//  ChosenMenu.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// The menu beside something that was chosen. Typed words and handwriting have
/// the same buttons in the same order, and a piece of a slide has them too, so
/// nobody has to look for one. What a thing can't do is missing.
@MainActor
struct ChosenMenu {
    /// Where it lies, with everything that is on the paper there.
    let piece: Piece
    let model: DocumentModel
    /// Printed words are in it too.
    var hasPrint = false
    /// What makes something else of it, such as typed words of handwriting.
    var change: UIAction?
    /// The way back from that.
    var back: UIAction?
    let onCard: () -> Void
    let onCopy: () -> Void
    var colours: [UIAction] = []
    /// What only this kind of thing can do.
    var own: [UIMenuElement] = []
    /// To the page before or after this one. A finger can drag it there too.
    var onMove: ((Int) -> Void)?
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    var elements: [UIMenuElement] {
        var elements: [UIMenuElement] = []
        elements += [change, back].compactMap(\.self)
        elements.append(Self.button(.card, action: onCard))
        if model.maps != nil, model.map == nil { elements.append(wish(.map)) }
        elements.append(Self.button(.copy, action: onCopy))
        if !colours.isEmpty {
            elements.append(UIMenu(title: L("Colour"), image: UIImage(systemName: "paintpalette"), children: colours))
        }
        elements += [
            UIMenu(title: L("More"), image: UIImage(systemName: "ellipsis"), children: more),
            UIAction(title: L("Delete"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in onDelete() },
        ]
        return elements
    }

    private var more: [UIMenuElement] {
        let copy = UIAction(title: L("Duplicate"), image: UIImage(systemName: "plus.square.on.square")) { _ in onDuplicate() }
        let rest = [wish(.ask), copy, wish(.cover)] + (model.isBoard ? [] : [wish(.write)]) + (hasPrint ? [wish(.summary)] : []) + [wish(.share)]
        let all: [UIMenuElement] = moves.map { rest + [$0] } ?? rest
        return own.isEmpty ? all : [UIMenu(options: .displayInline, children: own), UIMenu(options: .displayInline, children: all)]
    }

    private var moves: UIMenu? {
        guard let onMove, model.map == nil, !model.isBoard else { return nil }
        let ways = [(-1, L("The Page Before"), "arrow.up.doc"), (1, L("The Next Page"), "arrow.down.doc")].compactMap { step, title, symbol in
            model.page(beside: piece.page, by: step).map { page in UIAction(title: title, image: UIImage(systemName: symbol)) { _ in onMove(page) } }
        }
        guard !ways.isEmpty else { return nil }
        return UIMenu(title: L("Move to Another Page"), image: UIImage(systemName: "arrow.up.arrow.down.square"), children: ways)
    }

    private func wish(_ choice: PieceMenu.Choice) -> UIAction {
        Self.button(choice) { [model, piece] in model.wish = .piece(choice, piece) }
    }

    /// The same words and pictures as in the menu of a slide.
    private static func button(_ choice: PieceMenu.Choice, action: @escaping () -> Void) -> UIAction {
        UIAction(title: choice.title, image: UIImage(systemName: choice.symbol)) { _ in action() }
    }
}
