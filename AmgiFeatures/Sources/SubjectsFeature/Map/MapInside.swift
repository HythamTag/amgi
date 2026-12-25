//
//  MapInside.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Theme

/// A whole map as small shapes, on the box that holds it.
struct MapPreview: Hashable, Sendable {
    struct Shape: Hashable, Sendable {
        let rect: CGRect
        let tint: FolderTint
        let isMiddle: Bool
    }

    struct Branch: Hashable, Sendable {
        let points: [CGPoint]
        let tint: FolderTint
    }

    let shapes: [Shape]
    let branches: [Branch]
    let area: CGRect
    /// Without the middle.
    let count: Int

    /// Nobody can read words in it, so the sizes need not be exact.
    init(_ map: MindMap) {
        let boxes = map.boxes
        let sizes = boxes.map { box -> (UUID, MapSize) in
            let width = min(max(CGFloat(box.title.count) * 11 + 40, 150), 330)
            let more = map.look.onlyTitles ? 0 : CGFloat(min(box.parts.count, 4)) * 60
            return (box.id, MapSize(size: CGSize(width: width, height: 44 + more), head: 44))
        }
        let plan = MapPlan(map, sizes: Dictionary(uniqueKeysWithValues: sizes))
        shapes = map.rows().compactMap { row in
            plan.rects[row.box.id].map { Shape(rect: $0, tint: map.tint(of: row.box.id), isMiddle: row.level == 0) }
        }
        branches = plan.branches.map { Branch(points: $0.points, tint: map.tint(of: $0.child)) }
        area = plan.bounds ?? .zero
        count = boxes.count - 1
    }
}

/// What the box of a map shows of another map.
struct MapInside: Hashable, Sendable {
    /// Where a tap on it leads. `nil` while the lecture has no map.
    var source: PageItem.Source?
    var preview: MapPreview?
    /// The notes in there.
    var cards: [Int64] = []
}

/// A PDF of the folder, for a map with all of them.
struct FolderLecture: Sendable {
    let file: SubjectFile
    var source: PageItem.Source
}

extension MindMap {
    /// Does this box have a place for a map in it?
    func holdsMap(_ box: MapBox) -> Bool { box.inside != nil || (isOfFolder && box.slide != nil && box.parent != nil) }

    /// Everything below a box, as it would be on a map of its own.
    /// - Parameter center: of its middle.
    func own(_ id: UUID, center: CGPoint) -> MindMap {
        let title = self[id]?.title ?? "", branch = branch(of: id)
        var map = MindMap(title: title, center: center)
        let there = Set(branch.map(\.id)), middle = map.middle
        map.setBoxes([middle] + branch.dropFirst().map { box in
            var box = box
            // Next to the middle each branch needs its colour.
            if box.parent == id {
                box.parent = middle.id
                box.colourName = box.colourName ?? tint(of: box.id).rawValue
            }
            box.place = nil
            return box
        })
        map.lines = lines.filter { $0.from != id && $0.to != id && there.contains($0.from) && there.contains($0.to) }
        map.look = look
        let shape = shape(below: id)
        map.shape = shape
        return map
    }

    /// Without what is written beside its boxes: that stays on the old paper.
    var untucked: MindMap {
        var map = self
        map.setBoxes(boxes.map { box in
            var box = box
            box.tucked = nil
            return box
        })
        return map
    }

    /// The branch has a map of its own now, and the box holds it.
    mutating func put(_ inside: PageItem.Source?, in id: UUID, withoutBranch: Bool) {
        if withoutBranch { remove(Set(children(of: id).map(\.id))) }
        change(id) {
            $0.inside = inside
            if withoutBranch { $0.isFolded = false }
        }
    }

    /// One box for every lecture. Folders inside the folder are branches.
    mutating func add(_ lectures: [FolderLecture]) {
        let needsFolders = Set(lectures.map(\.file.folder)).count > 1
        for lecture in lectures {
            let title = lecture.file.folder.replacingOccurrences(of: "/", with: " › ")
            var parent = title.isEmpty ? nil : children(of: middle.id).first { $0.title == title && $0.slide == nil }?.id
            if parent == nil, needsFolders, !title.isEmpty { parent = add(MapBox(title: title), under: middle.id) }
            var box = MapBox(title: lecture.source.name)
            box.slide = lecture.source
            add(box, under: parent ?? middle.id)
        }
    }

    /// Lectures that came to the folder after its map.
    func missing(_ lectures: [FolderLecture]) -> [FolderLecture] {
        let slides = boxes.compactMap(\.slide)
        let files = Set(slides.map(\.file)), ids = Set(slides.compactMap(\.document))
        return lectures.filter { !files.contains($0.source.file) && !($0.source.document.map(ids.contains) ?? false) }
    }
}
