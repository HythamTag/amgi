//
//  MapArtist.swift
//  SubjectsFeature
//

import CoreGraphics
import SwiftUI
import Theme
import UIKit

/// A whole map: its boxes as they look, and where they lie.
struct MapArtist {
    let map: MindMap
    let boxes: [UUID: MapBoxDrawing]
    let plan: MapPlan
    private let known: [UUID: MapCards]
    private let inside: [UUID: MapInside]

    /// - Parameter known: how well someone knows the cards of each box.
    /// - Parameter covers: in a test, what stands on the covered boxes.
    /// - Parameter isTest: everything is in sight, or below its cover.
    init(
        _ map: MindMap, known: [UUID: MapCards] = [:], inside: [UUID: MapInside] = [:], covers: [UUID: String] = [:],
        isTest: Bool = false, old: [UUID: MapBoxDrawing] = [:]
    ) {
        self.map = map
        self.known = known
        self.inside = inside
        var links: [UUID: Int] = [:]
        for line in map.lines {
            links[line.from, default: 0] += 1
            links[line.to, default: 0] += 1
        }
        var boxes: [UUID: MapBoxDrawing] = [:], tints: [UUID: FolderTint] = [:]
        for box in map.rows().map(\.box) {
            // In reading order the parent has its colour already.
            let own = box.colourName.flatMap(FolderTint.init(rawValue:)) ?? box.parent.flatMap { tints[$0] } ?? .blue
            tints[box.id] = own
            let shows = isTest || !map.isClosed(box), hasContent = !box.parts.isEmpty || map.holdsMap(box)
            // A closed box without a name shows its first words.
            let title = box.title.isEmpty && !shows && hasContent ? box.shownName : box.title
            var look = MapBoxLook(title: title, parts: shows ? box.parts : [], tint: own, isMiddle: box.parent == nil)
            look.letters = map.letters(of: box)
            if !isTest, box.parent != nil, hasContent { look.isOpen = shows }
            if map.look.colours == .known, box.parent != nil { look.tint = (known[box.id]?.known ?? .new).tint }
            if map.look.showsNumbers {
                look.numbers = .init(
                    // In the map of a folder a box is a whole lecture.
                    page: map.isOfFolder ? nil : box.slide.map(\.pageName),
                    cards: known[box.id]?.count ?? box.cards.count, lines: links[box.id] ?? 0,
                    known: known[box.id]?.known
                )
            }
            look.cover = look.parts.isEmpty ? nil : covers[box.id]
            if shows { look.inside = Self.inside(box, on: map, inside[box.id]) }
            // Everything that is hidden needs no room. On a tidy map a box is as
            // large as what is in it, but someone may still want to write there.
            // Writing that came back needs its room too.
            let isBare = box.title.isEmpty && !hasContent, isSized = box.isSized == true
            if !map.isTidy || isBare || isSized || box.staysWritten == true, shows || !hasContent { look.room = box.room }
            look.isSized = isSized && look.room != nil && !isBare
            // The middle asks for its name with room for the pen, and is a
            // plain bar as soon as it has one.
            if look.isMiddle {
                let least = MapBoxDrawing.topicRoom, own = box.room ?? .zero
                look.room = isBare ? CGSize(width: max(least.width, own.width), height: max(least.height, own.height)) : isSized ? box.room : nil
            }
            let before = old[box.id]
            boxes[box.id] = before?.look == look ? before : MapBoxDrawing(look)
        }
        self.boxes = boxes
        var sizes = boxes.mapValues(\.size)
        for box in map.boxes { if let words = box.lineWords { sizes[box.id]?.words = Self.size(of: words) } }
        plan = MapPlan(map, sizes: sizes)
    }

    private static func inside(_ box: MapBox, on map: MindMap, _ found: MapInside?) -> MapBoxLook.Inside? {
        guard map.holdsMap(box) else { return nil }
        if let preview = found?.preview { return .map(preview) }
        return found == nil || box.inside != nil ? .waiting : .offer
    }

    /// A box with everything in it, also when the map shows less of it.
    func whole(_ box: MapBox) -> MapBoxDrawing {
        var look = MapBoxLook(title: box.title, parts: box.parts, tint: map.tint(of: box.id), isMiddle: false)
        look.letters = map.letters(of: box)
        look.inside = Self.inside(box, on: map, inside[box.id])
        look.numbers = .init(
            page: box.slide.map(\.pageName), cards: known[box.id]?.count ?? box.cards.count, lines: map.lines(of: box.id).count,
            known: known[box.id]?.known
        )
        return MapBoxDrawing(look, least: MapBoxDrawing.usualWidth)
    }

    /// Below the boxes, in the coordinates of `PaperLayout`.
    /// - Parameter visible: leaves out what nobody would see.
    func draw(in context: CGContext, folder: URL?, visible: CGRect? = nil) {
        context.saveGState()
        defer { context.restoreGState() }
        for (id, frame) in plan.frames { drawFrame(frame, tint(of: id)) }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for rule in plan.rules {
            context.addLines(between: rule)
            context.setStrokeColor(PaperTint.white.color(of: PaperInk.line).cgColor)
            context.setLineWidth(1)
            context.strokePath()
        }
        for branch in plan.branches {
            context.addPath(Self.path(branch.points))
            context.setStrokeColor(Self.line(tint(of: branch.child)).cgColor)
            context.setLineWidth(Self.lineWidth)
            context.strokePath()
        }
        for (id, place) in plan.words { if let words = map[id]?.lineWords { Self.draw(words, in: place, Self.line(tint(of: id))) } }
        if map.look.showsLines { for line in map.lines { draw(line, in: context) } }
        for (id, rect) in plan.rects where visible?.intersects(rect.insetBy(dx: -8, dy: -8)) != false {
            context.saveGState()
            context.translateBy(x: rect.minX, y: rect.minY)
            boxes[id]?.draw(in: context, folder: folder)
            context.restoreGState()
        }
        for (id, place) in plan.folds where map[id]?.isFolded == true { drawCount(map.hidden(below: id), at: place, tint(of: id)) }
    }

    private func tint(of id: UUID) -> FolderTint { boxes[id]?.look.tint ?? .blue }

    // MARK: Lines

    static let frameCorner: CGFloat = 20
    private static let wordsCorner: CGFloat = 13
    static let lineWidth: CGFloat = 2.5

    static func line(_ tint: FolderTint) -> UIColor { UIColor(tint.color(in: .light)).withAlphaComponent(0.7) }

    /// Lines between boxes are grey: they belong to no branch.
    static var grey: UIColor { UIColor(FolderTint.gray.color(in: .light)) }

    /// With round corners.
    static func path(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first, let last = points.last else { return path }
        path.move(to: first)
        for (number, corner) in points.enumerated().dropFirst().dropLast() {
            let before = points[number - 1], after = points[number + 1]
            let room = min(hypot(corner.x - before.x, corner.y - before.y), hypot(after.x - corner.x, after.y - corner.y)) / 2
            path.addArc(tangent1End: corner, tangent2End: after, radius: min(room, 14))
        }
        path.addLine(to: last)
        return path
    }

    static func path(_ curve: MapCurve) -> CGPath {
        let path = CGMutablePath()
        path.move(to: curve.start)
        path.addCurve(to: curve.end, control1: curve.first, control2: curve.second)
        return path
    }

    static func arrows(_ curve: MapCurve, _ arrow: MapLine.Arrow) -> CGPath {
        let path = CGMutablePath()
        let ends: [Bool] = switch arrow {
        case .none: []
        case .oneWay: [false]
        case .bothWays: [false, true]
        }
        for atStart in ends {
            let (one, tip, other) = curve.arrow(atStart: atStart)
            path.addLines(between: [one, tip, other])
        }
        return path
    }

    private func draw(_ line: MapLine, in context: CGContext) {
        guard let curve = plan.curves[line.id] else { return }
        context.saveGState()
        context.setStrokeColor(Self.grey.cgColor)
        context.setLineWidth(2)
        context.addPath(Self.arrows(curve, line.arrow))
        context.strokePath()
        context.setLineDash(phase: 0, lengths: [7, 6])
        context.addPath(Self.path(curve))
        context.strokePath()
        context.restoreGState()
        guard !line.words.isEmpty else { return }
        let size = Self.size(of: line.words)
        Self.draw(line.words, in: CGRect(x: curve.middle.x - size.width / 2, y: curve.middle.y - size.height / 2, width: size.width, height: size.height), nil)
    }

    // MARK: Words on a line

    private static func text(_ words: String) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: words, attributes: [
            .font: UIFont.systemFont(ofSize: 16, weight: .medium), .foregroundColor: PaperTint.white.color(of: WordTint.black), .paragraphStyle: style,
        ])
    }

    static func size(of words: String) -> CGSize {
        let size = text(words).size()
        return CGSize(width: size.width.rounded(.up) + 20, height: 26)
    }

    /// - Parameter edge: the colour of a branch. Other lines have none.
    private static func draw(_ words: String, in place: CGRect, _ edge: UIColor?) {
        let words = text(words), size = words.size(), shape = UIBezierPath(roundedRect: place, cornerRadius: place.height / 2)
        UIColor.white.setFill()
        shape.fill()
        if let edge {
            edge.setStroke()
            shape.stroke()
        }
        let width = min(size.width.rounded(.up), place.width - 8)
        words.draw(
            with: CGRect(x: place.midX - width / 2, y: place.midY - size.height / 2, width: width, height: size.height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil
        )
    }

    // MARK: Frames and numbers

    private func drawFrame(_ frame: CGRect, _ tint: FolderTint) {
        let color = UIColor(tint.color(in: .light)), shape = UIBezierPath(roundedRect: frame, cornerRadius: Self.frameCorner)
        color.withAlphaComponent(0.06).setFill()
        shape.fill()
        color.withAlphaComponent(0.5).setStroke()
        shape.lineWidth = 1.5
        shape.stroke()
    }

    private func drawCount(_ count: Int, at place: CGPoint, _ tint: FolderTint) {
        let words = NSAttributedString(string: count.formatted(), attributes: [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .semibold), .foregroundColor: UIColor(tint.color(in: .light)),
        ])
        let size = words.size(), side = max(size.width + 12, 26)
        UIColor.white.setFill()
        UIBezierPath(
            roundedRect: CGRect(x: place.x - side / 2, y: place.y - 13, width: side, height: 26), cornerRadius: Self.wordsCorner
        ).fill()
        words.draw(at: CGPoint(x: place.x - size.width / 2, y: place.y - size.height / 2))
    }
}

extension MindMap {
    /// A loose box with its upper left corner there.
    mutating func add(_ box: MapBox, from corner: CGPoint) {
        let id = add(box, under: middle.id), isClosed = isClosed(box)
        let look = MapBoxLook(title: isClosed ? box.shownName : box.title, parts: isClosed ? [] : box.parts), size = MapBoxDrawing(look).size.size
        let place = CGPoint(x: corner.x + size.width / 2 - center.x, y: corner.y + size.height / 2 - center.y)
        change(id) {
            $0.place = place
            $0.isLoose = true
        }
    }
}
