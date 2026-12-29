//
//  MapTree.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Theme

// MARK: Looking

extension MindMap {
    var middle: MapBox { boxes[0] }

    subscript(id: UUID?) -> MapBox? { id.flatMap { id in boxes.first { $0.id == id } } }

    func children(of id: UUID) -> [MapBox] { boxes.filter { $0.parent == id } }

    /// Children by their parent, for a look at the whole map at once.
    var families: [UUID: [MapBox]] {
        Dictionary(grouping: boxes.dropFirst()) { $0.parent ?? middle.id }
    }

    /// The boxes above, the nearest first.
    func parents(of id: UUID) -> [MapBox] {
        Array(sequence(first: self[id]) { self[$0?.parent] }.compactMap(\.self).dropFirst())
    }

    /// A box and everything below it, in reading order.
    func branch(of id: UUID) -> [MapBox] {
        guard let box = self[id] else { return [] }
        let families = families
        var branch: [MapBox] = []
        func add(_ box: MapBox) {
            branch.append(box)
            families[box.id]?.forEach(add)
        }
        add(box)
        return branch
    }

    /// How many boxes are out of sight below one.
    func hidden(below id: UUID) -> Int { branch(of: id).count - 1 }

    /// With the middle on level 0. In reading order, as a list shows it.
    /// - Parameter all: also what is folded away.
    func rows(all: Bool = false) -> [(box: MapBox, level: Int)] {
        let families = families
        var rows: [(box: MapBox, level: Int)] = []
        func add(_ box: MapBox, _ level: Int) {
            rows.append((box, level))
            if all || !box.isFolded { families[box.id]?.forEach { add($0, level + 1) } }
        }
        add(middle, 0)
        return rows
    }

    /// The deepest level.
    var levels: Int { rows(all: true).map(\.level).max() ?? 0 }

    func tint(of id: UUID) -> FolderTint {
        ([self[id]].compactMap(\.self) + parents(of: id)).lazy.compactMap { $0.colourName.flatMap(FolderTint.init(rawValue:)) }.first ?? .blue
    }

    /// How everything below a box stands.
    func shape(below id: UUID) -> MapShape {
        for box in [self[id]].compactMap(\.self) + parents(of: id) {
            guard let shape = box.shape else { continue }
            // Around a box in a branch there is no room.
            return shape.isOnlyForTheMiddle && id != middle.id ? .right : shape
        }
        return shape.isOnlyForTheMiddle && id != middle.id ? .right : shape
    }

    func lines(of id: UUID) -> [MapLine] { lines.filter { $0.from == id || $0.to == id } }

    /// One between any two boxes, or the one that leads to a box. That one has
    /// the `id` of its box.
    func line(_ id: UUID?) -> MapLine? {
        if let line = lines.first(where: { $0.id == id }) { return line }
        guard let box = self[id], let parent = box.parent, box.isLoose != true else { return nil }
        return MapLine(id: box.id, from: parent, to: box.id, words: box.lineWords ?? "", arrow: .none)
    }

    /// Those of them that no other one of them holds.
    func tops(of ids: Set<UUID>) -> [MapBox] {
        boxes.filter { box in ids.contains(box.id) && !parents(of: box.id).contains { ids.contains($0.id) } }
    }
}

// MARK: Changing

extension MindMap {
    /// Only its name is in sight.
    func isClosed(_ box: MapBox) -> Bool { box.isClosed ?? look.onlyTitles }

    mutating func setOnlyTitles(_ isOn: Bool) {
        look.onlyTitles = isOn
        setBoxes(boxes.map { box in
            var box = box
            box.isClosed = nil
            return box
        })
    }

    /// What a line says, or nothing any more.
    mutating func name(line id: UUID, _ words: String?) {
        if let number = lines.firstIndex(where: { $0.id == id }) {
            lines[number].words = words ?? ""
        } else {
            change(id) { $0.lineWords = words?.isEmpty == false ? words : nil }
        }
    }

    mutating func change(_ id: UUID, _ change: (inout MapBox) -> Void) {
        var all = boxes
        guard let number = all.firstIndex(where: { $0.id == id }) else { return }
        change(&all[number])
        setBoxes(all)
    }

    /// The first colour that the other branches of the middle don't have.
    private var nextTint: FolderTint {
        let used = children(of: middle.id).compactMap(\.colourName)
        let tints: [FolderTint] = [.blue, .green, .purple, .orange, .red, .teal, .pink, .gray]
        return tints.min { first, second in
            used.count { $0 == first.rawValue } < used.count { $0 == second.rawValue }
        } ?? .blue
    }

    /// - Parameter place: among the children, or `nil` for the end.
    @discardableResult
    mutating func add(_ new: MapBox, under parent: UUID, at place: Int? = nil) -> UUID {
        let parent = self[parent]?.id ?? middle.id
        var box = new
        box.parent = parent
        if parent == middle.id, box.colourName == nil { box.colourName = nextTint.rawValue }
        var all = boxes
        if let number = all.firstIndex(where: { $0.id == parent }) { all[number].isFolded = false }
        all.insert(box, at: slot(under: parent, at: place, in: all))
        setBoxes(all)
        return box.id
    }

    /// Where in the list a child has to go for this place among the children.
    private func slot(under parent: UUID, at place: Int?, in all: [MapBox]) -> Int {
        let children = all.indices.filter { all[$0].parent == parent }
        guard let place, children.indices.contains(place) else { return children.last.map { $0 + 1 } ?? all.count }
        return children[place]
    }

    /// The box right before or behind another one, with the same parent.
    @discardableResult
    mutating func add(_ new: MapBox, beside id: UUID, isBefore: Bool = false) -> UUID {
        guard let parent = self[id]?.parent, let place = children(of: parent).firstIndex(where: { $0.id == id }) else {
            return add(new, under: middle.id)
        }
        return add(new, under: parent, at: isBefore ? place : place + 1)
    }

    func canMove(_ ids: Set<UUID>, under parent: UUID) -> Bool {
        !ids.contains(middle.id) && !ids.contains(parent) && !parents(of: parent).contains { ids.contains($0.id) } && self[parent] != nil
    }

    /// With everything below them, before the child `before`, or at the end.
    mutating func move(_ ids: Set<UUID>, under parent: UUID, before: UUID? = nil) {
        guard canMove(ids, under: parent) else { return }
        var moved = tops(of: ids)
        let gone = Set(moved.map(\.id))
        var all = boxes.filter { !gone.contains($0.id) }
        let old = Set(moved.compactMap(\.parent))
        for number in moved.indices {
            // In a branch of another colour it gets that colour. As a branch
            // of the middle it keeps the one it had.
            if moved[number].parent != parent {
                moved[number].colourName = parent == middle.id ? tint(of: moved[number].id).rawValue : nil
                moved[number].place = nil
                // The words were about the two boxes.
                moved[number].lineWords = nil
            }
            moved[number].parent = parent
            moved[number].isLoose = nil
        }
        if let number = all.firstIndex(where: { $0.id == parent }), old != [parent] { all[number].isFolded = false }
        let place = before.flatMap { before in all.firstIndex { $0.id == before && $0.parent == parent } }
        all.insert(contentsOf: moved, at: place ?? slot(under: parent, at: nil, in: all))
        setBoxes(all)
    }

    /// Two become one: what is in `id`, and what is below it, goes to `other`.
    mutating func join(_ id: UUID, into other: UUID) {
        guard let box = self[id], let target = self[other], id != other, id != middle.id else { return }
        var all = boxes
        // What it is put into can be below it.
        let isBelow = parents(of: other).contains { $0.id == id }
        for number in all.indices {
            if all[number].id == other {
                if isBelow, target.parent == id { (all[number].parent, all[number].lineWords) = (box.parent, box.lineWords) }
                if box.title != target.title, !box.title.isEmpty {
                    if target.title.isEmpty {
                        all[number].title = box.title
                    } else {
                        all[number].parts.append(MapPart(.words(TypedText(lines: [.init(parts: [.init(text: box.title, isBold: true)])]))))
                    }
                }
                all[number].parts += box.parts
                all[number].cards += box.cards.filter { !target.cards.contains($0) }
                all[number].slide = target.slide ?? box.slide
                all[number].inside = target.inside ?? box.inside
            } else if all[number].parent == id {
                all[number].parent = isBelow ? box.parent : other
            }
        }
        all.removeAll { $0.id == id }
        setBoxes(all)
        for number in lines.indices {
            if lines[number].from == id { lines[number].from = other }
            if lines[number].to == id { lines[number].to = other }
        }
        tidyLines()
    }

    /// With everything below them. The middle always stays.
    mutating func remove(_ ids: Set<UUID>) {
        let gone = Set(tops(of: ids.subtracting([middle.id])).flatMap { branch(of: $0.id) }.map(\.id))
        setBoxes(boxes.filter { !gone.contains($0.id) })
        tidyLines()
    }

    private mutating func tidyLines() {
        let left = Set(boxes.map(\.id))
        var seen: Set<Set<UUID>> = []
        lines.removeAll { line in
            !left.contains(line.from) || !left.contains(line.to) || line.from == line.to || !seen.insert([line.from, line.to]).inserted
        }
    }

    /// One line is enough between two boxes. Returns the one that is there.
    @discardableResult
    mutating func connect(_ from: UUID, _ to: UUID) -> MapLine? {
        guard from != to, self[from] != nil, self[to] != nil else { return nil }
        if let old = lines.first(where: { Set([$0.from, $0.to]) == [from, to] }) { return old }
        let line = MapLine(from: from, to: to)
        lines.append(line)
        return line
    }

    // MARK: Folding

    mutating func setFolded(_ isFolded: Bool, _ ids: Set<UUID>) {
        let families = families
        var all = boxes
        for number in all.indices.dropFirst() where ids.contains(all[number].id) {
            all[number].isFolded = isFolded && families[all[number].id] != nil
        }
        setBoxes(all)
    }

    /// Shows everything down to a level, and nothing below it.
    mutating func fold(to level: Int) {
        let rows = rows(all: true)
        setFolded(false, Set(rows.filter { $0.level < level }.map(\.box.id)))
        setFolded(true, Set(rows.filter { $0.level >= level }.map(\.box.id)))
    }

    /// Opens what is above a box, so that it is in sight.
    mutating func reveal(_ id: UUID) { setFolded(false, Set(parents(of: id).map(\.id))) }
}

extension MapBox {
    /// The first line of what is in it, when it can be its name. A formula
    /// can't.
    var lineForName: String? {
        guard case .words(let text)? = parts.first?.content, let line = text.lines.first, line.parts.allSatisfy({ $0.formula == nil }) else { return nil }
        let words = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }

    /// Its first line goes up into the bar.
    mutating func nameByFirstLine() {
        guard let name = lineForName, case .words(var text)? = parts.first?.content else { return }
        text.lines.removeFirst()
        if text.isEmpty { parts.removeFirst() } else { parts[0].content = .words(text) }
        title = name
    }

    /// The name was no name: it is the first line of the rest again.
    mutating func putNameIntoText() {
        guard !title.isEmpty else { return }
        let line = TypedText.Line(parts: [.init(text: title)])
        if case .words(var text)? = parts.first?.content {
            text.lines.insert(line, at: 0)
            parts[0].content = .words(text)
        } else {
            parts.insert(MapPart(.words(TypedText(lines: [line])), written: written), at: 0)
        }
        title = ""
        written = nil
    }
}
