//
//  MapCopy.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Theme

/// Boxes on their way to another place: with everything below them, the lines
/// between them, and their files. Cards stay with the first ones, and so does
/// what is written on the paper beside them.
struct MapCopy: Codable, Hashable, Sendable {
    /// Each one after the one above it. The highest ones have no parent.
    private(set) var boxes: [MapBox]
    private(set) var lines: [MapLine]
    /// By their names in the boxes.
    private(set) var files: [String: Data] = [:]

    init(_ ids: Set<UUID>, of map: MindMap) {
        let tops = map.tops(of: ids.subtracting([map.middle.id])), highest = Set(tops.map(\.id))
        boxes = tops.flatMap { map.branch(of: $0.id) }.map { box in
            var box = box
            box.cards = []
            box.tucked = nil
            box.isLoose = nil
            box.place = nil
            if highest.contains(box.id) {
                box.parent = nil
                box.colourName = map.tint(of: box.id).rawValue
                box.lineWords = nil
            }
            // Writing that is on the paper now is in its file too.
            for number in box.parts.indices { box.parts[number].open = nil }
            return box
        }
        let there = Set(boxes.map(\.id))
        lines = map.lines.filter { there.contains($0.from) && there.contains($0.to) }
    }

    var tops: Set<UUID> { Set(boxes.filter { $0.parent == nil }.map(\.id)) }

    /// For apps that don't know boxes: a list.
    var words: String {
        var depths: [UUID: Int] = [:]
        return boxes.flatMap { box -> [String] in
            let depth = box.parent.flatMap { depths[$0] }.map { $0 + 1 } ?? 0
            depths[box.id] = depth
            let rows = [box.title] + box.parts.map(\.words)
            return rows.filter { !$0.isEmpty }.enumerated().map { String(repeating: "\t", count: depth + ($0.offset == 0 ? 0 : 1)) + $0.element }
        }.joined(separator: "\n")
    }

    // MARK: Files

    private static let ink = "derivation-"

    /// A derivation without a line has no file, and one that was never read
    /// has no words.
    mutating func pack(from folder: WritingFolder) throws {
        for name in Set(boxes.flatMap(\.files)) {
            let isDerivation = name.hasPrefix(Self.ink)
            if isDerivation, !FileManager.default.fileExists(atPath: folder.url.appending(path: name).path) { continue }
            files[name] = try Data(contentsOf: folder.url.appending(path: name))
        }
        for case .derivation(let id, _, nil) in boxes.flatMap(\.parts).map(\.content) {
            let words = WritingFolder.typedFile(id)
            files[words] = try? Data(contentsOf: folder.url.appending(path: words))
        }
    }

    /// Everything gets a name of its own there, so a change of the copy never
    /// changes the first one.
    func unpacked(in folder: WritingFolder) throws -> MapCopy {
        var derivations: [UUID: UUID] = [:], names: [String: String] = [:]
        for case .derivation(let id, _, nil) in boxes.flatMap(\.parts).map(\.content) { derivations[id] = UUID() }
        for (old, new) in derivations {
            names[InkKey.derivation(old).fileName] = InkKey.derivation(new).fileName
            names[WritingFolder.typedFile(old)] = WritingFolder.typedFile(new)
        }
        for name in files.keys where names[name] == nil {
            let parts = name.split(separator: "-", maxSplits: 1), type = name.split(separator: ".").last
            guard let kind = parts.first, let type, parts.count == 2 else { continue }
            names[name] = "\(kind)-\(UUID().uuidString).\(type)"
        }
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        for (old, data) in files {
            guard let new = names[old] else { continue }
            try data.write(to: folder.url.appending(path: new), options: .atomic)
        }

        let ids = Dictionary(uniqueKeysWithValues: boxes.map { ($0.id, UUID()) })
        var copy = self
        copy.files = [:]
        copy.boxes = boxes.compactMap { box in ids[box.id].map { box.copy($0, parent: box.parent.flatMap { ids[$0] }, names, derivations) } }
        copy.lines = lines.compactMap { line in
            guard let from = ids[line.from], let to = ids[line.to] else { return nil }
            return MapLine(from: from, to: to, words: line.words, arrow: line.arrow)
        }
        return copy
    }

    /// Whether all it needs came along.
    var isWhole: Bool { !boxes.isEmpty && boxes.flatMap(\.files).allSatisfy { files[$0] != nil || $0.hasPrefix(Self.ink) } }
}

private extension MapBox {
    func copy(_ id: UUID, parent: UUID?, _ names: [String: String], _ derivations: [UUID: UUID]) -> MapBox {
        var new = MapBox(id: id, parent: parent, title: title, colourName: colourName)
        new.parts = parts.map { part in
            var one = MapPart(part.content.renamed(names, derivations), size: part.size, written: part.written.map { names[$0] ?? $0 })
            (one.scale, one.isName, one.kind) = (part.scale, part.isName, part.kind)
            return one
        }
        (new.isFolded, new.isClosed, new.isFramed, new.shape) = (isFolded, isClosed, isFramed, shape)
        (new.room, new.isSized, new.staysWritten, new.lineWords) = (room, isSized, staysWritten, lineWords)
        (new.keepsWriting, new.letters) = (keepsWriting, letters)
        (new.slide, new.inside, new.written) = (slide, inside, written.map { names[$0] ?? $0 })
        return new
    }
}

private extension MapPart.Content {
    func renamed(_ names: [String: String], _ derivations: [UUID: UUID]) -> Self {
        switch self {
        case .words(let text): .words(text.renamed(names))
        case .formula(let tex, let file): .formula(tex: tex, file: names[file] ?? file)
        case .picture(let file, let source): .picture(file: names[file] ?? file, source: source)
        case .writing(let file): .writing(file: names[file] ?? file)
        case .derivation(let id, let title, let source): .derivation(id: derivations[id] ?? id, title: title, source: source)
        }
    }
}

extension MindMap {
    /// - Parameters:
    ///   - copy: with names and ids of its own.
    ///   - spot: where the first box comes to lie on a map that someone
    ///     arranges by hand. Without one it finds a free place by itself.
    mutating func add(_ copy: MapCopy, under parent: UUID, at spot: CGPoint? = nil) {
        let isBranch = parent != middle.id
        for box in copy.boxes {
            var new = box
            // In a branch it gets the colour of that branch.
            if box.parent == nil, isBranch { new.colourName = nil }
            if box.id == copy.boxes.first?.id, let spot, !isTidy { new.place = CGPoint(x: spot.x - center.x, y: spot.y - center.y) }
            put(new, under: box.parent ?? parent)
        }
        lines += copy.lines
    }

    /// Unlike `add` it unfolds nothing inside the copy.
    private mutating func put(_ box: MapBox, under parent: UUID) {
        let isFolded = self[parent]?.isFolded == true && box.parent != nil
        add(box, under: parent)
        if isFolded { change(parent) { $0.isFolded = true } }
    }

    /// Each one comes right behind the one it is a copy of.
    mutating func duplicate(_ copy: MapCopy, of tops: [UUID]) {
        let news = copy.boxes.filter { $0.parent == nil }
        for (old, new) in zip(tops, news) {
            var box = new
            box.colourName = self[old]?.colourName
            add(box, beside: old)
        }
        for box in copy.boxes { if let parent = box.parent { put(box, under: parent) } }
        lines += copy.lines
    }
}

extension MapModel {
    /// The middle holds the map together and has no copy.
    var canCopy: Bool { !chosen.subtracting([map.middle.id]).isEmpty }

    private func packed(_ ids: Set<UUID>) throws -> MapCopy? {
        guard let model else { return nil }
        endNaming()
        // What was written a moment ago is in no file yet.
        model.save()
        var copy = MapCopy(ids, of: map)
        guard !copy.boxes.isEmpty else { return nil }
        try copy.pack(from: model.folder)
        return copy
    }

    func copyChosen() throws { try packed(chosen).map(ItemClipboard.copy) }

    func duplicateChosen() throws {
        guard let model, let copy = try packed(chosen) else { return }
        let new = try copy.unpacked(in: model.folder), tops = map.tops(of: chosen.subtracting([map.middle.id])).map(\.id)
        change { $0.duplicate(new, of: tops) }
        choose(new.tops)
    }

    /// Below the chosen box, or as branches of the middle.
    func paste(_ copy: MapCopy, at spot: CGPoint? = nil) throws {
        guard let model, copy.isWhole else { return }
        let new = try copy.unpacked(in: model.folder), parent = spot == nil && chosen.count == 1 ? chosen.first : nil
        change { $0.add(new, under: parent ?? $0.middle.id, at: spot) }
        choose(new.tops)
        // Without a spot nobody knows yet where it went.
        if spot == nil { show(new.tops) }
    }
}
