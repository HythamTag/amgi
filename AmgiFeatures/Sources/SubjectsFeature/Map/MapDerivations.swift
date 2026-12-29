//
//  MapDerivations.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import PencilKit
import Theme

/// A side page of a box, such as the steps of a formula. It can be pages long,
/// so the box shows one line, and a tap on it opens the paper beside the map.
struct MapDerivation: Hashable, Sendable {
    let id: UUID
    var title: String
    /// Beside a slide: it stays there, and a tap goes to it.
    var source: PageItem.Source?
    var kind: String?

    var shownTitle: String { title.isEmpty ? SidePageKind.of(kind).name : title }

    /// Longer writing would make a box larger than all others.
    static let long: CGFloat = 900

    /// How many sheets of paper that would be.
    static func pages(of size: CGSize) -> Int { max(Int((size.height / DerivationPanel.paperWidth / 1.414).rounded(.up)), 1) }
}

extension MapPart {
    var derivation: MapDerivation? {
        guard case .derivation(let id, let title, let source) = content else { return nil }
        return MapDerivation(id: id, title: title, source: source, kind: kind)
    }

    /// Handwriting of any length.
    init(folding ink: PKDrawing, id: UUID = UUID(), in folder: WritingFolder) throws {
        guard ink.bounds.height > MapDerivation.long else {
            try self.init(ink, id: id, in: folder)
            return
        }
        let derivation = UUID()
        try folder.save(ink.dataRepresentation(), for: .derivation(derivation))
        self.init(id: id, .derivation(id: derivation, title: "", source: nil), size: ink.bounds.size)
        kind = SidePageKind.next().id
    }
}

extension MindMap {
    /// The box with this derivation in it.
    func box(ofDerivation id: UUID) -> MapBox? { boxes.first { $0.parts.contains { $0.derivation?.id == id } } }

    func derivation(_ id: UUID) -> MapDerivation? {
        boxes.lazy.flatMap(\.parts).compactMap(\.derivation).first { $0.id == id }
    }

    /// All that are written here, in the order of the boxes.
    var derivations: [(box: MapBox, derivation: MapDerivation)] {
        rows(all: true).flatMap { row in row.box.parts.compactMap(\.derivation).filter { $0.source == nil }.map { (row.box, $0) } }
    }

    mutating func changeDerivation(_ id: UUID, _ change: (inout MapPart) -> Void) {
        guard let box = box(ofDerivation: id) else { return }
        self.change(box.id) { box in
            guard let place = box.parts.firstIndex(where: { $0.derivation?.id == id }) else { return }
            change(&box.parts[place])
        }
    }
}

extension MapModel {
    func openDerivation(_ id: UUID, on model: DocumentModel) {
        endNaming()
        guard let box = map.box(ofDerivation: id), let derivation = map.derivation(id) else { return }
        if let source = derivation.source { return model.wish = .source(source) }
        // A list or a wall would lie above the paper.
        setStyle(.map)
        chosen = [box.id]
        if let shown = shownDerivation(id) { model.open(shown) }
    }

    func addSidePage(to box: UUID, on model: DocumentModel) {
        let new = UUID()
        var part = MapPart(.derivation(id: new, title: "", source: nil))
        part.kind = SidePageKind.next().id
        add([part], to: box)
        openDerivation(new, on: model)
    }

    /// As one beside a slide: the box stands for the formula.
    func shownDerivation(_ id: UUID) -> Derivation? {
        guard let box = map.box(ofDerivation: id), let derivation = map.derivation(id) else { return nil }
        let title = derivation.title.isEmpty ? box.title : derivation.title
        return Derivation(id: id, title: title, page: 0, rect: plan.rects[box.id] ?? .zero, created: .distantPast, kind: derivation.kind)
    }

    func setKind(_ kind: String, ofDerivation id: UUID) { change { $0.changeDerivation(id) { $0.kind = kind } } }

    func renameDerivation(_ id: UUID, to title: String) {
        change { map in
            map.changeDerivation(id) { part in
                guard case .derivation(let id, _, let source) = part.content else { return }
                part.content = .derivation(id: id, title: title, source: source)
            }
        }
    }

    /// Its paper stays for a while, so that “Undo” can bring it back.
    func takeOffDerivation(_ id: UUID) {
        guard let box = map.box(ofDerivation: id) else { return }
        change { $0.change(box.id) { $0.parts.removeAll { $0.derivation?.id == id } } }
        note = L("Side page taken out of the box")
    }
}
