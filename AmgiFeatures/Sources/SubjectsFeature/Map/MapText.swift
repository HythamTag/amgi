//
//  MapText.swift
//  SubjectsFeature
//

import Foundation
import UniformTypeIdentifiers

extension UTType {
    /// What other map apps save.
    static let opml = UTType(importedAs: "org.opml.opml", conformingTo: .xml)
}

/// A map as text. Other map apps, such as MindNode, XMind and Freeplane, open
/// OPML files.
enum MapText {
    static func opml(_ map: MindMap) -> String {
        let families = map.families
        var lines = ["<?xml version=\"1.0\" encoding=\"UTF-8\"?>", "<opml version=\"2.0\">", "  <head>"]
        lines.append("    <title>\(escaped(map.middle.title))</title>")
        lines += ["  </head>", "  <body>"]
        func add(_ box: MapBox, _ level: Int) {
            let space = String(repeating: "  ", count: level + 2)
            var words = box.parts.map(\.words).filter { !$0.isEmpty }.joined(separator: "\n"), name = box.title
            // Other apps know no box without a name.
            if name.isEmpty { (name, words) = (words, "") }
            var line = "\(space)<outline text=\"\(escaped(name))\""
            // Most apps show this as the note of a box.
            if !words.isEmpty { line += " _note=\"\(escaped(words))\"" }
            let below = families[box.id] ?? []
            guard !below.isEmpty else { return lines.append(line + "/>") }
            lines.append(line + ">")
            below.forEach { add($0, level + 1) }
            lines.append("\(space)</outline>")
        }
        add(map.middle, 0)
        lines += ["  </body>", "</opml>"]
        return lines.joined(separator: "\n") + "\n"
    }

    static func escaped(_ text: String) -> String {
        var new = ""
        for character in text.unicodeScalars {
            switch character {
            case "&": new += "&amp;"
            case "<": new += "&lt;"
            case ">": new += "&gt;"
            case "\"": new += "&quot;"
            case "\n": new += "&#10;"
            // XML has no place for the other control characters.
            case _ where character.value < 32: new += " "
            default: new.unicodeScalars.append(character)
            }
        }
        return new
    }
}
