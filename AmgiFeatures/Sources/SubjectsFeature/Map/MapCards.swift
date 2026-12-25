//
//  MapCards.swift
//  SubjectsFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import PencilKit
import Theme
import UIKit

/// The cards of one box.
struct MapCards: Hashable, Sendable {
    /// Without those that are gone from the collection.
    var count: Int
    /// `nil` without cards.
    var known: MapKnown?
}

/// Which cards of a map someone knows.
struct MapNotes: Equatable, Sendable {
    var there: Set<Int64> = []
    var missed: Set<Int64> = []
    var new: Set<Int64> = []
    var safe: Set<Int64> = []

    /// The weakest card decides: a box is safe when all of it is.
    func cards(_ notes: [Int64]) -> MapCards {
        let left = notes.filter(there.contains)
        let known: MapKnown? = if left.isEmpty { nil }
            else if left.contains(where: missed.contains) { .missed }
            else if left.allSatisfy(new.contains) { .new }
            else if left.allSatisfy(safe.contains) { .safe }
            else { .learning }
        return MapCards(count: left.count, known: known)
    }

    /// - Parameter inside: the cards of the maps in the boxes.
    func all(of map: MindMap, inside: [UUID: [Int64]]) -> [UUID: MapCards] {
        Dictionary(uniqueKeysWithValues: map.boxes.compactMap { box in
            if let more = inside[box.id], !more.isEmpty { return (box.id, many(Array(Set(box.cards + more)))) }
            return box.cards.isEmpty ? nil : (box.id, cards(box.cards))
        })
    }

    /// Three weeks between two answers: from there on Anki calls it known.
    static func read(_ notes: [Int64]) async throws -> MapNotes {
        guard !notes.isEmpty else { return MapNotes() }
        @Dependency(\.noteClient) var client
        let own = "nid:" + notes.map(String.init).joined(separator: ",")
        func find(_ what: String) async throws -> Set<Int64> {
            Set(try await client.searchIDs(own + what, .created).map(\.rawValue))
        }
        return MapNotes(
            there: try await find(""), missed: try await find(" prop:lapses>=4 -is:suspended"), new: try await find(" is:new"),
            // A note with two cards is safe when none of them is below that.
            safe: try await find(" prop:ivl>=21").subtracting(try await find(" (is:new or prop:ivl<21)"))
        )
    }
}

extension MapNotes {
    /// Of a whole lecture one weak card says little, so here the share counts.
    func many(_ notes: [Int64]) -> MapCards {
        let left = notes.filter(there.contains)
        guard !left.isEmpty else { return MapCards(count: 0) }
        func share(_ some: Set<Int64>) -> Double { Double(left.count(where: some.contains)) / Double(left.count) }
        let known: MapKnown = if share(new) > 0.95 { .new } else if share(safe) >= 0.8 { .safe } else if share(missed) >= 0.2 { .missed } else { .learning }
        return MapCards(count: left.count, known: known)
    }
}

// MARK: A card of a box

extension MapBox {
    /// Its words and formulas below each other.
    var words: TypedText {
        TypedText(lines: parts.flatMap { part -> [TypedText.Line] in
            switch part.content {
            case .words(let text): text.lines
            case .formula(let tex, let file): [.init(parts: [.init(.init(tex: tex, file: file, size: part.size, depth: 0))])]
            case .picture, .writing, .derivation: []
            }
        })
    }

    /// Its pictures and its handwriting below each other, on white.
    @MainActor
    func picture(folder: URL) -> UIImage? {
        let all = parts.compactMap { part -> UIImage? in
            switch part.content {
            case .picture(let file, _): ItemPictures.shared.picture(at: folder.appending(path: file))
            case .writing(let file): WritingPictures.shared.picture(at: folder.appending(path: file), pixels: 2)
            case .derivation(let id, _, let source):
                source == nil ? WritingFolder(url: folder).ink(.derivation(id)).flatMap { try? PKDrawing(data: $0) }?.picture() : nil
            case .words, .formula: nil
            }
        }
        guard let width = all.map(\.size.width).max() else { return nil }
        let gap: CGFloat = 16, most = min(width, 1200)
        let sizes = all.map { picture in
            let factor = min(1, most / max(picture.size.width, 1))
            return CGSize(width: picture.size.width * factor, height: picture.size.height * factor)
        }
        let height = sizes.reduce(0) { $0 + $1.height } + gap * CGFloat(all.count + 1)
        let whole = CGRect(x: 0, y: 0, width: most + 2 * gap, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        return UIGraphicsImageRenderer(size: whole.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(whole)
            var y = gap
            for (picture, size) in zip(all, sizes) {
                picture.draw(in: CGRect(origin: CGPoint(x: gap, y: y), size: size))
                y += size.height + gap
            }
        }
    }
}
