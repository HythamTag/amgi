//
//  PaperMenu.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// Comes where a finger was held on an empty spot: paste right there, or choose
/// everything.
@MainActor
final class PaperMenu {
    private weak var page: PageView?
    private let model: DocumentModel
    private var spot: PageSpot?
    private var beside: BesideMenu?

    init(page: PageView, model: DocumentModel) {
        self.page = page
        self.model = model
        beside = BesideMenu(for: page) { [weak self] in self?.place } elements: { [weak self] in self?.elements ?? [] }
    }

    /// - Parameter point: on the paper.
    func show(at point: CGPoint) {
        guard let page else { return }
        spot = PageSpot(page: page.number, point: point)
        beside?.show()
    }

    private var place: CGRect? {
        guard let page, let point = spot?.point else { return nil }
        return CGRect(x: point.x * page.scale, y: point.y * page.scale, width: 0, height: 0)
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
}
