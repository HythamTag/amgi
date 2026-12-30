//
//  DocumentSearch.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting
import PDFKit

/// A place where the words are that someone looks for.
struct SearchHit: Identifiable, Equatable {
    let id: Int
    let page: Int
    let rect: CGRect?
    let text: String
    /// On a map. It can be folded away, so it has no place of its own.
    var box: UUID?
    /// Written on the paper beside the page.
    var derivation: UUID?
}

extension DocumentModel {
    /// Reads what is written by hand, so that `find` knows it too.
    func readInk() async {
        save()
        let lines = await SearchIndex.shared.lines(in: folder.url, name: subject + "/" + file.id)
        inkWords = lines.flatMap { file, lines in lines.compactMap { index.own($0.texts, at: $0.rect, in: file) } }
    }

    /// From the first page to the last.
    func find(_ text: String) -> [SearchHit] {
        guard let query = SearchQuery(text) else { return [] }
        let own = (index.searchable + inkWords).compactMap { own -> SearchHit? in
            guard let text = own.texts.first(where: { query.score($0) != nil }) else { return nil }
            // The paper of a derivation is no place on the page.
            let rect = own.derivation == nil ? own.rect : index.derivations.first { $0.id == own.derivation }?.rect
            return SearchHit(
                id: 0, page: own.page, rect: rect, text: own.label ?? query.piece(of: text.shown), box: own.box, derivation: own.derivation
            )
        }
        let all = (own + (document?.places(of: query) ?? [])).filter { !isHidden($0.page) }
        return all.enumerated()
            .sorted {
                let first = index.place(of: $0.element.page), second = index.place(of: $1.element.page)
                return first == second ? ($0.element.rect?.minY ?? 0, $0.offset) < ($1.element.rect?.minY ?? 0, $1.offset) : first < second
            }
            .enumerated()
            .map { number, one in
                let hit = one.element
                return SearchHit(id: number, page: hit.page, rect: hit.rect, text: hit.text, box: hit.box, derivation: hit.derivation)
            }
    }

    /// Goes to something of someone's own, wherever it is.
    func go(to page: Int, rect: CGRect?, box: UUID?, derivation: UUID?) {
        if let derivation, box != nil {
            map?.openDerivation(derivation, on: self)
        } else if let one = index.derivations.first(where: { $0.id == derivation }) {
            open(one)
            show(page: one.page, rect: one.rect)
        } else if let box {
            map?.setStyle(.map)
            map?.choose(box)
        } else {
            show(page: min(page, max(pageCount - 1, 0)), rect: rect)
        }
    }
}

private extension PDFDocument {
    func places(of query: SearchQuery) -> [SearchHit] {
        var found = findString(query.text, withOptions: [.caseInsensitive, .diacriticInsensitive])
        // Not one after the other, but on one page.
        if found.isEmpty, query.words.count > 1 { found = selections(of: query) }
        return found.prefix(200).compactMap { selection in
            guard let page = selection.pages.first else { return nil }
            let line = selection.copy() as? PDFSelection
            line?.extendForLineBoundaries()
            let shown = SearchText.oneLine(line?.string ?? selection.string ?? query.text)
            return SearchHit(id: 0, page: index(for: page), rect: page.paperRect(selection.bounds(for: page)), text: shown)
        }
    }

    /// The first of the words on each page that has all of them.
    private func selections(of query: SearchQuery) -> [PDFSelection] {
        (0..<pageCount).compactMap { number in
            autoreleasepool {
                guard let page = page(at: number), let text = page.string, query.score(SearchText(text)) != nil,
                      let first = query.ranges(in: text).first else { return nil }
                return page.selection(for: NSRange(first, in: text))
            }
        }
    }
}
