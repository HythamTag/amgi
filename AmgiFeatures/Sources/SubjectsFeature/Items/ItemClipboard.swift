//
//  ItemClipboard.swift
//  SubjectsFeature
//

import Foundation
import PencilKit
import Theme
import UIKit

/// Copies items between pages, notebooks and other apps. Other apps get the
/// words or the picture.
@MainActor
enum ItemClipboard {
    private static let itemType = "com.amgiapp.page-item"
    private static let fileType = "com.amgiapp.page-item-file"
    private static let groupType = "com.amgiapp.page-group"
    private static let boxesType = "com.amgiapp.map-boxes"

    /// Handwriting and things that were in one frame, from its corner on.
    struct Group: Codable {
        var ink: Data
        var items: [PageItem]
        var size: CGSize
        var files: [String: Data]
    }

    /// Other apps get a picture of it.
    static func copy(_ group: Group, picture: UIImage?) {
        var types: [String: Any] = [groupType: (try? JSONEncoder().encode(group)) ?? Data()]
        if let picture = picture?.pngData() { types["public.png"] = picture }
        UIPasteboard.general.setItems([types])
    }

    /// `files` by their names in the item.
    static func copy(_ item: PageItem, files: [String: Data]) {
        var types: [String: Any] = [itemType: (try? JSONEncoder().encode(item)) ?? Data()]
        if !files.isEmpty { types[fileType] = try? JSONEncoder().encode(files) }
        switch item.content {
        case .text(let text), .note(let text): types["public.utf8-plain-text"] = text.words { "$\($0)$" }
        case .formula(let tex, _): types["public.utf8-plain-text"] = tex
        case .picture(let file, _): types["public.jpeg"] = files[file]
        }
        UIPasteboard.general.setItems([types])
    }

    /// A piece of a slide: for this app with the place it is from.
    static func copy(_ picture: UIImage, from source: PageItem.Source) {
        guard let made = picture.pngData().flatMap(ItemPicture.made) else { return }
        let item = PageItem(page: 0, rect: CGRect(origin: .zero, size: made.size), content: .picture(file: "", source: source))
        copy(item, files: ["": made.data])
    }

    /// Boxes of a map. Everywhere else they are a list.
    static func copy(_ boxes: MapCopy) {
        var types: [String: Any] = [boxesType: (try? JSONEncoder().encode(boxes)) ?? Data()]
        if !boxes.words.isEmpty { types["public.utf8-plain-text"] = boxes.words }
        UIPasteboard.general.setItems([types])
    }

    /// Without a look at what it is: the iPad would ask whether it may.
    static var hasSomething: Bool {
        let board = UIPasteboard.general
        return board.hasStrings || board.hasImages || board.contains(pasteboardTypes: [groupType, itemType, boxesType])
    }

    enum Found {
        case group(Group)
        case boxes(MapCopy)
        case item(PageItem, files: [String: Data])
        case picture(Data)
        case words(String)
    }

    static func read() -> Found? {
        let board = UIPasteboard.general
        if let data = board.data(forPasteboardType: groupType), let group = try? JSONDecoder().decode(Group.self, from: data) { return .group(group) }
        if let data = board.data(forPasteboardType: itemType), let item = try? JSONDecoder().decode(PageItem.self, from: data) {
            let files = board.data(forPasteboardType: fileType).flatMap { try? JSONDecoder().decode([String: Data].self, from: $0) }
            return .item(item, files: files ?? [:])
        }
        if let data = board.data(forPasteboardType: boxesType), let boxes = try? JSONDecoder().decode(MapCopy.self, from: data) { return .boxes(boxes) }
        if let picture = board.image?.pngData() { return .picture(picture) }
        return board.string.flatMap { $0.isEmpty ? nil : .words($0) }
    }
}

extension DocumentModel {
    func copy(_ item: PageItem) {
        // The writing stays with the words that were made of it.
        var item = item
        item.writing = nil
        let files = item.files.compactMap { name in (try? Data(contentsOf: folder.url.appending(path: name))).map { (name, $0) } }
        ItemClipboard.copy(item, files: Dictionary(files) { first, _ in first })
    }

    func copy(_ picked: Picked) {
        let load = load(of: picked), way = CGAffineTransform(translationX: -picked.rect.minX, y: -picked.rect.minY)
        let strokes = drawing(for: key(of: picked.page)).strokes, ink = PKDrawing(strokes: load.ink.sorted().map { strokes[$0] })
        let things = items(on: picked.page).filter { load.items.contains($0.id) }.map { item -> PageItem in
            var new = item
            new.writing = nil
            new.rect = item.rect.applying(way)
            return new
        }
        let files = things.flatMap(\.files).compactMap { name in (try? Data(contentsOf: folder.url.appending(path: name))).map { (name, $0) } }
        ItemClipboard.copy(ItemClipboard.Group(
            ink: ink.transformed(using: way).dataRepresentation(), items: things, size: picked.rect.size, files: Dictionary(files) { first, _ in first }
        ), picture: ink.strokes.isEmpty ? nil : ink.picture())
    }

    /// Whether there was something to paste.
    func paste(at spot: PageSpot? = nil) throws -> Bool {
        let wanted = spot, spot = spot ?? middleSpot
        switch ItemClipboard.read() {
        case .boxes(let boxes):
            if let map { try map.paste(boxes, at: wanted?.point) } else if !boxes.words.isEmpty { addWords(boxes.words, at: spot) } else { return false }
        case .group(let group): try paste(group, at: spot)
        case .item(let item, let files): try paste(item, files: files, at: spot)
        case .picture(let data): try addPicture(data, name: L("Picture"), at: spot)
        case .words(let words):
            let answer = MarkdownText.parse(words)
            if MarkdownText.isRich(answer) {
                let target = spot
                Task { [weak self] in
                    guard let self else { return }
                    let text = await self.typedMarkdown(answer, source: words)
                    self.addWords(text, at: target)
                }
            } else {
                addWords(words, at: spot)
            }
        case nil: return false
        }
        return true
    }

    private func paste(_ group: ItemClipboard.Group, at spot: PageSpot) throws {
        guard layout.pages.indices.contains(spot.page), let ink = try? PKDrawing(data: group.ink), group.items.flatMap(\.files).allSatisfy({ group.files[$0] != nil }) else { return }
        var names: [String: String] = [:]
        for (old, data) in group.files {
            let isFormula = old.hasSuffix("pdf")
            names[old] = try folder.addItemFile(data, kind: isFormula ? "formula" : "picture", type: isFormula ? "pdf" : "jpg")
        }
        let page = layout.paper(of: spot.page)
        // What is wider than the page becomes smaller.
        let factor = min(1, page.width * 0.9 / max(group.size.width, 1), page.height * 0.9 / max(group.size.height, 1))
        let size = CGSize(width: group.size.width * factor, height: group.size.height * factor)
        let place = PageItem.inside(CGRect(x: spot.point.x - size.width / 2, y: spot.point.y - size.height / 2, width: size.width, height: size.height), of: page)
        let way = CGAffineTransform(scaleX: factor, y: factor).concatenating(CGAffineTransform(translationX: place.minX, y: place.minY))
        put(ink.transformed(using: way), group.items.map { item in
            var new = item.applying(way)
            new.content = item.content.renamed(names, text: new.text)
            return new
        }, on: spot.page)
    }

    /// Every file gets a new name in this document.
    private func paste(_ item: PageItem, files: [String: Data], at spot: PageSpot) throws {
        guard item.files.allSatisfy({ files[$0] != nil }) else { return }
        let isPicture = if case .picture = item.content { true } else { false }
        var names: [String: String] = [:]
        for (old, data) in files {
            names[old] = try folder.addItemFile(data, kind: isPicture ? "picture" : "formula", type: isPicture ? "jpg" : "pdf")
        }
        add(item.content.renamed(names), size: item.rect.size, at: spot, colour: item.colour)
    }
}

private extension PageItem.Content {
    /// - Parameter new: the same words in another size.
    func renamed(_ names: [String: String], text new: TypedText? = nil) -> Self {
        switch self {
        case .text(let text): .text((new ?? text).renamed(names))
        case .note(let text): .note((new ?? text).renamed(names))
        case .formula(let tex, let file): .formula(tex: tex, file: names[file] ?? file)
        case .picture(let file, let source): .picture(file: names[file] ?? file, source: source)
        }
    }
}

extension TypedText {
    func renamed(_ names: [String: String]) -> TypedText {
        var new = self
        for line in new.lines.indices {
            for part in new.lines[line].parts.indices {
                guard let file = new.lines[line].parts[part].formula?.file else { continue }
                new.lines[line].parts[part].formula?.file = names[file] ?? file
            }
        }
        return new
    }
}
