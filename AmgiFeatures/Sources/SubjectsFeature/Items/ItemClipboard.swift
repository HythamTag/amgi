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

    static func copy(_ item: PageItem, file: Data?) {
        var types: [String: Any] = [itemType: (try? JSONEncoder().encode(item)) ?? Data()]
        if let file { types[fileType] = file }
        switch item.content {
        case .text(let text), .note(let text): types["public.utf8-plain-text"] = text.plain
        case .formula(let tex, _): types["public.utf8-plain-text"] = tex
        case .picture: types["public.jpeg"] = file
        }
        UIPasteboard.general.setItems([types])
    }

    /// A piece of a slide: for this app with the place it is from.
    static func copy(_ picture: UIImage, from source: PageItem.Source) {
        guard let made = picture.pngData().flatMap(ItemPicture.made) else { return }
        let item = PageItem(page: 0, rect: CGRect(origin: .zero, size: made.size), content: .picture(file: "", source: source))
        copy(item, file: made.data)
    }

    enum Found {
        case item(PageItem, file: Data?)
        case picture(Data)
        case words(String)
    }

    static func read() -> Found? {
        let board = UIPasteboard.general
        if let data = board.data(forPasteboardType: itemType), let item = try? JSONDecoder().decode(PageItem.self, from: data) {
            return .item(item, file: board.data(forPasteboardType: fileType))
        }
        if let picture = board.image?.pngData() { return .picture(picture) }
        return board.string.flatMap { $0.isEmpty ? nil : .words($0) }
    }
}

extension DocumentModel {
    func copy(_ item: PageItem) {
        ItemClipboard.copy(item, file: item.file.flatMap { try? Data(contentsOf: folder.url.appending(path: $0)) })
    }

    /// Whether there was something to paste.
    func paste(at spot: PageSpot? = nil) throws -> Bool {
        let spot = spot ?? middleSpot
        switch ItemClipboard.read() {
        case .item(let item, let file): try paste(item, file: file, at: spot)
        case .picture(let data): try addPicture(data, name: L("Picture"), at: spot)
        case .words(let words): addWords(words, at: spot)
        case nil: return false
        }
        return true
    }

    private func paste(_ item: PageItem, file: Data?, at spot: PageSpot) throws {
        var content = item.content
        switch content {
        case .text, .note: break
        case .formula(let tex, _):
            guard let file else { return }
            content = .formula(tex: tex, file: try folder.addItemFile(file, kind: "formula", type: "pdf"))
        case .picture(_, let source):
            guard let file else { return }
            content = .picture(file: try folder.addItemFile(file, kind: "picture", type: "jpg"), source: source)
        }
        add(content, size: item.rect.size, at: spot, colour: item.colour)
    }
}
