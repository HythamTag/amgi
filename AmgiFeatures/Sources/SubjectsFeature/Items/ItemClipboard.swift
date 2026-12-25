//
//  ItemClipboard.swift
//  SubjectsFeature
//

import Foundation
import Theme
import UIKit

/// Copies items between pages, notebooks and other apps. Other apps get the
/// words or the picture.
@MainActor
enum ItemClipboard {
    private static let itemType = "com.amgiapp.page-item"
    private static let fileType = "com.amgiapp.page-item-file"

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

    enum Found {
        case item(PageItem, files: [String: Data])
        case picture(Data)
        case words(String)
    }

    static func read() -> Found? {
        let board = UIPasteboard.general
        if let data = board.data(forPasteboardType: itemType), let item = try? JSONDecoder().decode(PageItem.self, from: data) {
            let files = board.data(forPasteboardType: fileType).flatMap { try? JSONDecoder().decode([String: Data].self, from: $0) }
            return .item(item, files: files ?? [:])
        }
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

    /// Whether there was something to paste.
    func paste(at spot: PageSpot? = nil) throws -> Bool {
        let spot = spot ?? middleSpot
        switch ItemClipboard.read() {
        case .item(let item, let files): try paste(item, files: files, at: spot)
        case .picture(let data): try addPicture(data, name: L("Picture"), at: spot)
        case .words(let words): addWords(words, at: spot)
        case nil: return false
        }
        return true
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
    func renamed(_ names: [String: String]) -> Self {
        switch self {
        case .text(let text): .text(text.renamed(names))
        case .note(let text): .note(text.renamed(names))
        case .formula(let tex, let file): .formula(tex: tex, file: names[file] ?? file)
        case .picture(let file, let source): .picture(file: names[file] ?? file, source: source)
        }
    }
}

private extension TypedText {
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
