//
//  PaperMenu.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// Comes where a finger was held on an empty spot: paste right there, or choose
/// everything.
@MainActor
final class PaperMenu: NSObject, UIEditMenuInteractionDelegate {
    private weak var page: PageView?
    private let model: DocumentModel
    private var spot: PageSpot?
    private lazy var interaction = UIEditMenuInteraction(delegate: self)

    init(page: PageView, model: DocumentModel) {
        self.page = page
        self.model = model
        super.init()
        page.addInteraction(interaction)
    }

    /// - Parameter point: on the paper.
    func show(at point: CGPoint) {
        guard let page else { return }
        spot = PageSpot(page: page.number, point: point)
        guard !elements.isEmpty else { return }
        let place = CGPoint(x: point.x * page.scale, y: point.y * page.scale)
        interaction.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: place))
    }

    private var elements: [UIMenuElement] {
        guard let spot else { return [] }
        var elements: [UIMenuElement] = []
        if ItemClipboard.hasSomething {
            elements.append(UIAction(title: L("Paste"), image: UIImage(systemName: "doc.on.clipboard")) { [model] _ in model.wish = .paste(spot) })
        }
        if model.hasSomething(on: spot.page) {
            elements.append(UIAction(title: L("Choose Everything"), image: UIImage(systemName: "selection.pin.in.out")) { [weak page] _ in
                page?.chooseEverything()
            })
        }
        return elements
    }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        UIMenu(children: elements)
    }
}
