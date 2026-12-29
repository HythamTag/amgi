//
//  WordLinks.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Observation
import PDFKit
import Theme

/// The name of a box, found in the words of a slide.
struct WordLink: Identifiable, Equatable {
    /// Of the box.
    var id: UUID { box.id }
    let box: MapBox
    let map: SubjectFile
    let tint: FolderTint
    let page: Int
    /// One for each line, as in `PaperLayout`.
    let rects: [CGRect]

    var rect: CGRect { rects.reduce(CGRect.null) { $0.union($1) } }
}

/// Underlines what someone has on a map already, wherever a lecture talks
/// about it.
@Observable @MainActor
final class WordLinks {
    nonisolated static let key = "subjects.wordLinks"

    private struct Known: Sendable {
        struct Box: Sendable {
            var box: MapBox
            var map: SubjectFile
            var tint: FolderTint
        }

        var words: MapWords
        var boxes: [Box]
        /// On so many slides that they are in the footer, or say nothing.
        var tooOften: Set<Int>
    }

    /// One more every time that there are others, `nil` without any.
    private(set) var round: Int?

    @ObservationIgnored private var known: Known?
    @ObservationIgnored private var shown: [Int: [WordLink]] = [:]
    @ObservationIgnored private var loads = 0

    /// - Parameter isOn: whether someone wants to see them.
    func load(for model: DocumentModel, isOn: Bool) async {
        var new: Known?
        if isOn, model.document != nil, let maps = model.maps { new = await Self.read(maps, model.file, model.subject) }
        guard !Task.isCancelled else { return }
        known = new
        shown = [:]
        loads += 1
        round = new == nil ? nil : loads
    }

    func links(on page: Int, of model: DocumentModel) -> [WordLink] {
        if let there = shown[page] { return there }
        guard let known, let paper = model.document?.printedPage(at: page), let text = paper.string else { return [] }
        let links = known.words.hits(in: text).compactMap { hit -> WordLink? in
            let one = known.boxes[hit.name]
            guard !known.tooOften.contains(hit.name), !one.box.isAbout(page, of: model) else { return nil }
            let rects = (paper.selection(for: hit.range)?.selectionsByLine() ?? [])
                .compactMap { paper.paperRect($0.bounds(for: paper)) }.filter { $0.width > 1 && $0.height > 1 }
            return rects.isEmpty ? nil : WordLink(box: one.box, map: one.map, tint: one.tint, page: page, rects: rects)
        }
        shown[page] = links
        return links
    }

    @concurrent
    private static func read(_ maps: SubjectMaps, _ file: SubjectFile, _ subject: Subject.ID) async -> Known? {
        let all = maps.all().flatMap { closed in
            closed.map.boxes.filter { $0.id != closed.map.middle.id && $0.saysSomething }
                .map { Known.Box(box: $0, map: closed.file, tint: closed.map.tint(of: $0.id)) }
        }
        // Of two boxes with one name the one with more in it is better.
        let boxes = all.filter { !$0.box.parts.isEmpty } + all.filter { $0.box.parts.isEmpty && !$0.box.cards.isEmpty }
            + all.filter { $0.box.parts.isEmpty && $0.box.cards.isEmpty }
        let words = MapWords(boxes.map(\.box.title))
        guard !words.isEmpty else { return nil }
        let pages = await SearchIndex.shared.pages(of: file.url, name: subject + "/" + file.id)
        let most = max(pages.count, 12)
        let often = words.spread(in: pages.map(\.shown)).filter { $0.value * 3 > most }
        return Known(words: words, boxes: boxes, tooOften: Set(often.keys))
    }
}

private extension MapBox {
    /// Without that there is nothing to show but the name again.
    nonisolated var saysSomething: Bool { !parts.isEmpty || !cards.isEmpty || slide != nil }

    /// Whether it was made from this page, or from the one just before.
    @MainActor
    func isAbout(_ page: Int, of model: DocumentModel) -> Bool {
        guard let slide, slide.document.map({ $0 == model.index.id }) ?? (slide.file == model.file.id) else { return false }
        return (slide.page...slide.page + 3).contains(page)
    }
}
