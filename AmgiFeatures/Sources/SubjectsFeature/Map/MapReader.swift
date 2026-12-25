//
//  MapReader.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation

/// Boxes from an OPML file of another map app.
final class MapReader: NSObject, XMLParserDelegate {
    private var map: MindMap
    /// The boxes that are open now, from the outside in.
    private var open: [UUID] = []
    private var title: String?
    private var isTitle = false
    private var failure = false

    private init(center: CGPoint) { map = MindMap(title: "", center: center) }

    /// `nil` for a file that is not a map.
    static func map(from data: Data, name: String, center: CGPoint) -> MindMap? {
        let reader = MapReader(center: center), parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse(), !reader.failure else { return nil }
        return reader.finished(name)
    }

    /// With one box at the top that is the middle. Otherwise the file is.
    private func finished(_ name: String) -> MindMap? {
        var map = map
        let top = map.children(of: map.middle.id)
        guard !top.isEmpty else { return nil }
        if top.count == 1, let only = top.first {
            map = map.own(only.id, center: map.center)
            map.change(map.middle.id) { $0.parts = only.parts }
        } else {
            map.change(map.middle.id) { $0.title = title ?? name }
        }
        return map
    }

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]
    ) {
        switch name.lowercased() {
        case "title": isTitle = true
        case "outline":
            // Some apps write a new line in a name.
            let words = (attributes["text"] ?? attributes["title"] ?? "").split(whereSeparator: \.isNewline).joined(separator: " ")
            var box = MapBox(title: words)
            if let note = attributes["_note"], !note.isEmpty {
                box.parts = [MapPart(.words(TypedText(lines: note.split(whereSeparator: \.isNewline).map { .init(parts: [.init(text: String($0))]) })))]
            }
            open.append(map.add(box, under: open.last ?? map.middle.id))
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name.lowercased() {
        case "title": isTitle = false
        case "outline": _ = open.popLast()
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isTitle { title = (title ?? "") + string }
    }

    func parser(_ parser: XMLParser, parseErrorOccurred error: any Error) { failure = true }
}
