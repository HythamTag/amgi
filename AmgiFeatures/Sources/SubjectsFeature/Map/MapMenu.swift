//
//  MapMenu.swift
//  SubjectsFeature
//

import Handwriting
import SwiftUI
import Theme
import UIKit

/// The menu beside the chosen boxes of a map: the same words, in the same
/// order, as for everything else that someone can choose. What stands on the
/// map already, such as the "+" and the button that folds, is not in it again.
@MainActor
struct MapMenu {
    let map: MapModel
    let model: DocumentModel

    var elements: [UIMenuElement] {
        if let box = map.one { single(box) } else { several }
    }

    private func button(_ title: String, _ symbol: String, _ attributes: UIMenuElement.Attributes = [], action: @escaping @MainActor () -> Void) -> UIAction {
        UIAction(title: title, image: UIImage(systemName: symbol), attributes: attributes) { [map] _ in
            // The next tap on the box is for the menu again.
            map.withdrawOffer()
            action()
        }
    }

    // MARK: One box

    private func single(_ box: MapBox) -> [UIMenuElement] {
        let isMiddle = box.id == map.map.middle.id, hasBranch = !map.map.children(of: box.id).isEmpty
        var elements: [UIMenuElement] = [button(L("Open"), "arrow.up.left.and.arrow.down.right") { map.open(box.id) }]
        if box.inside != nil { elements.append(button(L("Go In"), NotebookKind.map.symbol) { map.enter(box.id) }) }
        if model.cards != nil { elements.append(button(L("New Card…"), "rectangle.stack.badge.plus") { map.wish = .card(box) }) }
        elements.append(button(L("Connect"), "point.topleft.down.to.point.bottomright.curvepath") { map.connecting = box.id })
        if let writing { elements.append(writing) }
        if let fit { elements.append(fit) }
        elements.append(look([hasBranch || isMiddle ? shapes(of: box, isMiddle: isMiddle) : nil]))
        elements.append(more([about(box, isMiddle: isMiddle), hasBranch && !isMiddle ? branch(of: box) : [], others]))
        if !isMiddle { elements.append(delete) }
        return elements
    }

    private func about(_ box: MapBox, isMiddle: Bool) -> [UIMenuElement] {
        var elements = [button(box.title.isEmpty ? L("Give It a Name") : L("Rename"), "pencil") { map.rename(box.id) }]
        if map.map.line(box.id) != nil {
            elements.append(button(L("Words on Its Line…"), "character.cursor.ibeam") { map.line = box.id })
        }
        if !isMiddle, !box.parts.isEmpty || map.map.holdsMap(box) {
            let isClosed = map.map.isClosed(box)
            elements.append(button(
                isClosed ? L("Show Its Content") : L("Show Only Its Name"), isClosed ? "rectangle.expand.vertical" : "rectangle.compress.vertical"
            ) { map.toggleContent(box.id) })
        }
        if !isMiddle, map.map.rows(all: true).count > 2 {
            elements.append(button(L("Put Under Another Box…"), "arrow.turn.down.right") { map.putsUnder(box.id) })
        }
        return elements
    }

    private func branch(of box: MapBox) -> [UIMenuElement] {
        var elements = [button(L("Show Only This Branch"), "scope") { map.setFocus(box.id) }]
        if let study { elements.append(study) }
        if model.cards != nil {
            elements.append(button(L("New Cards From This Branch…"), "rectangle.stack.badge.plus") {
                map.cardsWish = .init(boxes: Set(map.map.branch(of: box.id).map(\.id)))
            })
        }
        return elements
    }

    // MARK: Several boxes

    private var several: [UIMenuElement] {
        let boxes = map.map.rows(all: true).map(\.box.id).filter(map.chosen.contains)
        var elements: [UIMenuElement] = []
        if model.cards != nil {
            elements.append(button(L("New Cards…"), "rectangle.stack.badge.plus") { map.cardsWish = .init(boxes: map.chosen) })
        }
        if boxes.count == 2 {
            elements.append(button(L("Connect"), "point.topleft.down.to.point.bottomright.curvepath") {
                map.stopChoosing()
                map.connect(boxes[0], boxes[1])
            })
        }
        elements.append(button(L("Join Into One"), "square.on.square") { map.joinChosen() })
        if let writing { elements.append(writing) }
        if let fit { elements.append(fit) }
        elements.append(look([]))
        elements.append(more([study.map { [$0] } ?? [], others]))
        elements.append(delete)
        return elements
    }

    // MARK: For all of them

    private var others: [UIMenuElement] {
        var elements: [UIMenuElement] = []
        if let area = map.chosenArea {
            elements.append(button(PieceMenu.Choice.ask.title, PieceMenu.Choice.ask.symbol) { model.wish = .piece(.ask, Piece(page: 0, rect: area)) })
        }
        if map.canCopy {
            elements.append(button(PieceMenu.Choice.copy.title, PieceMenu.Choice.copy.symbol) { map.wish = .copy })
            elements.append(button(L("Duplicate"), "plus.square.on.square") { map.wish = .duplicate })
        }
        if !map.isChoosing { elements.append(button(L("Choose More Boxes"), "checkmark.circle") { map.isChoosing = true }) }
        return elements
    }

    /// With everything below them.
    private var study: UIAction? {
        guard map.canStudy, !map.cards(below: map.chosen).isEmpty else { return nil }
        return button(map.one == nil ? L("Study These Cards") : L("Study This Branch"), "play") { map.wish = .studyAll(map.chosen) }
    }

    private var delete: UIAction {
        button(L("Delete"), "trash", .destructive) { map.takeOff(map.chosen) }
    }

    private func more(_ groups: [[UIMenuElement]]) -> UIMenu {
        UIMenu(title: L("More"), image: UIImage(systemName: "ellipsis"), children: groups.filter { !$0.isEmpty }.map {
            UIMenu(options: .displayInline, children: $0)
        })
    }

    /// One button for both ways: into type as long as something is
    /// handwriting, and then back.
    private var writing: UIAction? {
        let ids = map.chosen
        if map.pen.canBeType(ids) { return button(L("Turn Into Type"), WritingSign.type) { map.pen.turnIntoType(ids) } }
        guard map.pen.canBeWriting(ids) else { return nil }
        return button(L("Back to My Writing"), WritingSign.back) { map.pen.bringBackWriting(ids) }
    }

    /// Only where it changes something.
    private var fit: UIAction? {
        let ids = map.chosen
        guard map.canFit(ids) else { return nil }
        return button(L("Fit to Content"), "arrow.down.right.and.arrow.up.left") { map.fitSize(ids) }
    }

    // MARK: How they look

    /// Everything about the look is behind one button.
    private func look(_ own: [UIMenuElement?]) -> UIMenu {
        let isFramed = map.chosen.allSatisfy { map.map[$0]?.isFramed == true }
        let frame = button(isFramed ? L("No Frame") : map.one == nil ? L("Frame Around Each") : L("Frame Around It"), "rectangle.dashed") { map.toggleFrame(map.chosen) }
        return UIMenu(title: L("Look"), image: UIImage(systemName: "paintpalette"), children: ([colours, letters] as [UIMenuElement]) + own.compactMap(\.self) + [frame])
    }

    /// Size, side and font together. Larger and smaller can be tapped again
    /// and again.
    private var letters: UIMenu {
        let now = map.letters
        func step(_ title: String, _ symbol: String, isUp: Bool) -> UIAction {
            button(title, symbol, now.scaled(isUp: isUp) == nil ? [.keepsMenuPresented, .disabled] : .keepsMenuPresented) { map.scaleLetters(isUp: isUp) }
        }
        let sizes = [step(L("Larger"), "textformat.size.larger", isUp: true), step(L("Smaller"), "textformat.size.smaller", isUp: false)]
        var all = [button(L("Use for This Whole Map"), NotebookKind.map.symbol) { map.useLettersForAll() }]
        if map.chosen.contains(where: { map.map[$0].map(map.map.letters)?.side != nil }) {
            all.insert(button(L("Automatic Alignment"), "wand.and.stars") { map.setSide(nil) }, at: 0)
        }
        if map.chosen.contains(where: { map.map[$0]?.letters != nil }) {
            all.append(button(L("As in the Rest of the Map"), "arrow.up") { map.followLetters() })
        }
        return UIMenu(title: L("Text"), image: UIImage(systemName: WritingSign.letters), children: [
            UIMenu(title: L("Size"), options: .displayInline, preferredElementSize: .medium, children: sizes),
            TextSide.menu(map.shownSide) { map.setSide($0) },
        ] + LettersMenu.fonts(now.font) { font in
            map.withdrawOffer()
            map.setFont(font)
        } + [UIMenu(options: .displayInline, children: all)])
    }

    /// Everything below a box gets its colour too.
    private var colours: UIMenu {
        let tints = Set(map.chosen.map(map.map.tint)), now = tints.count == 1 ? tints.first : nil
        var elements: [UIMenuElement] = FolderTint.allCases.map { tint in
            let action = button(tint.label, "circle.fill") { map.setColour(tint) }
            action.image = action.image?.withTintColor(MapInk().line(tint), renderingMode: .alwaysOriginal)
            action.state = tint == now ? .on : .off
            return action
        }
        if map.canFollow {
            elements.append(UIMenu(options: .displayInline, children: [button(L("Same as the Box Above"), "arrow.up") { map.setColour(nil) }]))
        }
        return UIMenu(title: L("Colour"), image: UIImage(systemName: "circle.lefthalf.filled"), children: elements)
    }

    /// Of the middle it is the shape of the whole map.
    private func shapes(of box: MapBox, isMiddle: Bool) -> UIMenu {
        let now = map.map.shape(below: box.id)
        var elements: [UIMenuElement] = MapShape.allCases.filter { isMiddle || !$0.isOnlyForTheMiddle }.map { shape in
            let action = button(shape.label, "list.bullet.indent") { map.setShape(shape, below: isMiddle ? nil : box.id) }
            action.image = MapShapePicture.image(of: shape) ?? action.image
            action.state = shape == now ? .on : .off
            return action
        }
        if !isMiddle, box.shape != nil {
            let same = button(L("As in the Rest of the Map"), "arrow.up") { map.setShape(nil, below: box.id) }
            elements.append(UIMenu(options: .displayInline, children: [same]))
        }
        return UIMenu(title: L("Shape"), image: UIImage(systemName: "list.bullet.indent"), children: elements)
    }
}
