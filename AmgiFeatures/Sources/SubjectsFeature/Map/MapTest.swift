//
//  MapTest.swift
//  SubjectsFeature
//

import Foundation
import Theme

/// One time through a map: the names are there, everything else is covered.
struct MapTest: Equatable {
    /// All boxes with something to remember.
    private(set) var asked: Set<UUID>
    /// The boxes and lines that are still closed.
    var covered: Set<UUID>
    private(set) var knew: [UUID: Bool] = [:]
    /// The one that was opened last and waits for an answer.
    private(set) var open: UUID?
    /// The first words of what is below a cover.
    var showsHints = false
    /// The result is there.
    var isOver = false

    /// - Parameter boxes: only these, or all.
    init(of map: MindMap?, only boxes: Set<UUID>? = nil) {
        let all = map?.boxes.filter { !$0.parts.isEmpty && boxes?.contains($0.id) != false } ?? []
        asked = Set(all.map(\.id))
        let lines = map?.lines.filter { !$0.words.isEmpty && boxes == nil } ?? []
        covered = asked.union(lines.map(\.id))
    }

    var opened: Int { asked.count - asked.intersection(covered).count }
    var known: Int { knew.values.count { $0 } }

    mutating func open(_ id: UUID) {
        guard asked.contains(id), !isOver else { return }
        // Someone who goes on without an answer did not know it for sure.
        covered.remove(id)
        open = id
    }

    mutating func answer(_ isKnown: Bool) {
        guard let id = open else { return }
        knew[id] = isKnown
        open = nil
        if knew.count == asked.count { isOver = true }
    }

    /// What was not known, or not opened at all, in reading order.
    func missed(on map: MindMap) -> [MapBox] {
        map.rows(all: true).map(\.box).filter { asked.contains($0.id) && knew[$0.id] != true }
    }

    func covers(on map: MindMap) -> [UUID: String] {
        guard !isOver else { return [:] }
        return Dictionary(uniqueKeysWithValues: map.boxes.filter { covered.contains($0.id) }.map {
            // Without a name nobody could know what is asked.
            ($0.id, showsHints || $0.title.isEmpty ? $0.hint : L("Tap to check"))
        })
    }

    func shown(_ line: MapLine) -> MapLine {
        guard covered.contains(line.id), !isOver else { return line }
        var new = line
        new.words = "?"
        return new
    }
}

extension MapBox {
    /// The first words, or what kind of thing it is.
    var hint: String {
        for part in parts {
            switch part.content {
            case .words(let text):
                let words = text.plain.split(whereSeparator: \.isWhitespace)
                guard let first = words.first else { continue }
                return (words.count < 3 ? [first] : Array(words.prefix(3))).joined(separator: " ") + " …"
            case .formula: return L("A formula")
            case .picture: return L("A picture")
            case .writing: return L("My writing")
            case .derivation: return L("A derivation")
            }
        }
        return ""
    }
}
