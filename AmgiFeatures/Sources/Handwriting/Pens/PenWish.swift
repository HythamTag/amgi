//
//  PenWish.swift
//  Handwriting
//

import Foundation
package import PencilKit
import Theme

/// What a line of the pen was meant to do, when it was meant to do more than
/// to be there.
package enum PenWish {
    /// The pen stood still at its end, so a clean shape takes its place.
    case clean(PKStroke, as: PKStroke, isStraight: Bool)
    /// Back and forth over something. `gone` is the older ink below it.
    case crossOut(PKStroke, Scribble, gone: [PKStroke])
    /// The pencil only touched the paper. A dot of an "i" looks the same, so
    /// the paper decides what it means.
    case tap(PKStroke)

    /// What the paper loses.
    package var gone: [PKStroke] {
        switch self {
        case .clean(let line, _, _): [line]
        case .crossOut(let line, _, let gone): gone + [line]
        case .tap: []
        }
    }

    /// The same with other places, as when the paper starts beside the canvas.
    package func moved(by move: CGAffineTransform) -> PenWish {
        guard !move.isIdentity else { return self }
        return switch self {
        case .clean(let line, let new, let isStraight): .clean(line.moved(by: move), as: new.moved(by: move), isStraight: isStraight)
        case .crossOut(let line, let scribble, let gone):
            .crossOut(line.moved(by: move), scribble.moved(by: move), gone: gone.map { $0.moved(by: move) })
        case .tap(let dot): .tap(dot.moved(by: move))
        }
    }

    /// The rest of the ink, with the clean shape where the rough one was.
    package func applied(to ink: [PKStroke]) -> [PKStroke] {
        switch self {
        case .clean(let line, let new, _): return ink.map { $0.mark == line.mark ? new : $0 }
        case .crossOut:
            let gone = Set(gone.map(\.mark))
            return ink.filter { !gone.contains($0.mark) }
        case .tap: return ink
        }
    }
}

/// What would be gone if a scribble ended now. The paper shows it in red.
package enum Doomed: Equatable {
    case area(CGRect)
    case way([CGPoint])

    package func moved(by move: CGAffineTransform) -> Doomed {
        switch self {
        case .area(let rect): .area(rect.applying(move))
        case .way(let points): .way(points.map { $0.applying(move) })
        }
    }
}

/// Paper that holds more than ink, such as the boxes of a map.
@MainActor
package protocol TakesPenWishes: PKCanvasView {
    /// Returns whether nothing is left to do.
    var onWish: ((PenWish) -> Bool)? { get }
    /// What a scribble would take away, when that is more than the ink below it.
    var onScratch: ((Scribble, _ ink: [PKStroke]) -> [Doomed])? { get }
    /// There are boxes on it, and three strokes over the edge of one count.
    var hasBoxes: Bool { get }
    /// The line that is being drawn, and `nil` at its end.
    var onTrail: (([CGPoint]?) -> Void)? { get }
    /// The way of the eraser so far, and `nil` when it was none after all.
    var onErase: ((_ rubber: Rubber?, _ isEnd: Bool) -> Void)? { get }
}

/// Listens to every line and finds out what it was meant to do.
@MainActor
final class PenWishes {
    private struct Candidate {
        var line: PenTrail.Line
        var shape: CleanShape?
        var scribble: Scribble?
        var isTap = false
    }

    /// Lines in pieces on one paper.
    private struct Cut {
        var since: Date
        /// So many the paper gets.
        var pieces = 1
    }

    /// The pen is down somewhere.
    var isWriting: () -> Bool = { false }
    /// The pieces of a line become one in a moment.
    var isJoining: Bool { !joins.isEmpty }

    private let trail = PenTrail()
    let care = PenCare()
    /// The last line on each paper, and what it was drawn with.
    private var lastLines: [ObjectIdentifier: (line: PenTrail.Line, tool: PKInkingTool)] = [:]
    private var joins: [ObjectIdentifier: Cut] = [:]
    private var lastEnd = Date.distantPast
    private static let still: TimeInterval = 0.1
    private let defaults: UserDefaults
    /// The last lines that were more than ink.
    private var candidates: [Candidate] = []
    private var shape: CleanShape?
    private let preview = CAShapeLayer()
    /// The line under the pen crosses something out: what was there before it.
    private var scratched: (ink: [(stroke: PKStroke, rect: CGRect)], shown: [Doomed])?
    private var lastScratch = Date.distantPast
    private let red = CAShapeLayer()

    init(defaults: UserDefaults) {
        self.defaults = defaults
        preview.fillColor = nil
        preview.lineCap = .round
        preview.lineJoin = .round
        preview.zPosition = 1000
        red.zPosition = 999
        red.fillColor = UIColor.systemRed.withAlphaComponent(0.2).cgColor
        red.strokeColor = UIColor.systemRed.withAlphaComponent(0.75).cgColor
        red.lineWidth = 2
        red.lineCap = .round
        red.lineJoin = .round
        trail.onMove = { [weak self] in self?.moved(on: $0, $1) }
        trail.onEnd = { [weak self] in self?.ended(on: $0, $1) }
        trail.onGoesOn = { [weak self] in self?.goesOn(on: $0, $1) }
        trail.onDown = { [weak self] canvas, touch in
            self?.care.began(on: canvas) { touch.phase == .ended || touch.phase == .cancelled }
        }
        care.onFree = { [weak self] in self?.bringBack(on: $0) }
    }

    func watch(_ canvas: PKCanvasView) { trail.watch(canvas) }

    private func isOn(_ key: String) -> Bool { defaults.object(forKey: key) as? Bool ?? true }

    // MARK: While someone draws

    func moved(on canvas: PKCanvasView, _ line: PenTrail.Line) {
        if line.isEraser { return rub(on: canvas, line, isEnd: false) }
        if scratches(on: canvas, line) { (canvas as? any TakesPenWishes)?.onTrail?(nil) } else { (canvas as? any TakesPenWishes)?.onTrail?(line.points) }
        guard line.isHeld else {
            if shape != nil { drop() }
            return
        }
        guard shape == nil, isOn(WritingTools.Keys.cleansShapes), let tool = canvas.tool as? PKInkingTool,
              let found = CleanShape(line.points, scale: canvas.zoomScale), tool.inkType != .marker || found.isStraight else { return }
        // It shows at once what becomes of the line. Who goes on drawing keeps
        // the rough one.
        shape = found
        let path = CGMutablePath(), zoom = CGAffineTransform(scaleX: canvas.zoomScale, y: canvas.zoomScale)
        for piece in found.pieces { path.addLines(between: piece.map { $0.applying(zoom) }) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        preview.path = path
        preview.lineWidth = max(tool.width * canvas.zoomScale, 2)
        preview.strokeColor = canvas.tintColor.withAlphaComponent(0.55).cgColor
        canvas.layer.addSublayer(preview)
        CATransaction.commit()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func drop() {
        shape = nil
        preview.removeFromSuperlayer()
        scratched = nil
        red.removeFromSuperlayer()
    }

    private func scribble(_ line: PenTrail.Line, on canvas: PKCanvasView) -> Scribble? {
        guard let tool = canvas.tool as? PKInkingTool, tool.inkType != .marker, isOn(WritingTools.Keys.crossesOut), let ink = InkStroke(points: line.points) else { return nil }
        return Scribble(ink, scale: canvas.zoomScale, hasEdges: (canvas as? any TakesPenWishes)?.hasBoxes == true)
    }

    /// Shows in red what goes when the line ends now. Who goes on over more of
    /// it sees more of it.
    /// - Returns: whether the line crosses out.
    private func scratches(on canvas: PKCanvasView, _ line: PenTrail.Line) -> Bool {
        guard line.points.count > 12, Date.now.timeIntervalSince(lastScratch) > 0.06 else { return scratched != nil }
        lastScratch = .now
        guard let scribble = scribble(line, on: canvas) else {
            if scratched != nil {
                scratched = nil
                red.removeFromSuperlayer()
            }
            return false
        }
        // Asking for all of the ink takes a moment, so only once for each line.
        let ink = scratched?.ink ?? canvas.drawing.strokes.map { ($0, $0.renderBounds) }
        let near = ink.filter { $0.rect.insetBy(dx: -40, dy: -40).intersects(scribble.bounds) }.map(\.stroke), gone = scribble.crossedOut(near)
        let doomed = (canvas as? any TakesPenWishes)?.onScratch.map { $0(scribble, gone) } ?? gone.map { .area($0.renderBounds) }
        guard scratched?.shown != doomed else { return true }
        scratched = (ink, doomed)
        let zoom = CGAffineTransform(scaleX: canvas.zoomScale, y: canvas.zoomScale), path = CGMutablePath()
        for one in doomed {
            switch one.moved(by: zoom) {
            case .area(let rect): path.addPath(UIBezierPath(roundedRect: rect.insetBy(dx: -3, dy: -3), cornerRadius: AmgiRadius.small).cgPath)
            case .way(let points): path.addPath(CGPath.line(points, width: 8))
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        red.path = path
        if red.superlayer !== canvas.layer { canvas.layer.addSublayer(red) }
        CATransaction.commit()
        return true
    }

    private func rub(on canvas: PKCanvasView, _ line: PenTrail.Line, isEnd: Bool) {
        guard let paper = canvas as? any TakesPenWishes, let tool = canvas.tool as? PKEraserTool else { return }
        paper.onErase?(Rubber(line.points, radius: max(tool.width / 2, 4) / line.scale), isEnd)
    }

    // MARK: In pieces

    /// What looked like the end of a line was none.
    private func goesOn(on canvas: PKCanvasView, _ line: PenTrail.Line) {
        candidates.removeAll { $0.line.start == line.start }
        guard !line.isEraser else { return }
        let id = ObjectIdentifier(canvas), isFirst = joins[id] == nil
        // The paper counts the time on its own, but almost the same.
        joins[id, default: Cut(since: line.start.addingTimeInterval(-1))].pieces += 1
        guard isFirst else { return }
        Task { [weak self, weak canvas] in
            // Other ink would end the line under the pen, and in the middle of
            // fast writing nobody should wait for it.
            while let self, canvas != nil, isWriting() || Date.now.timeIntervalSince(lastEnd) < Self.still { try? await Task.sleep(for: .milliseconds(25)) }
            // The paper gets a line a moment after its end.
            for _ in 0..<20 {
                guard let cut = self?.joins[id], let canvas, self?.isWriting() != true, canvas.inks(since: cut.since) < cut.pieces else { break }
                try? await Task.sleep(for: .milliseconds(25))
            }
            guard let self, let cut = joins.removeValue(forKey: id) else { return }
            if !isWriting() { canvas?.join(since: cut.since) }
        }
    }

    // MARK: At its end

    func ended(on canvas: PKCanvasView, _ line: PenTrail.Line?) {
        lastEnd = .now
        lastLines[ObjectIdentifier(canvas)] = nil
        let paper = canvas as? any TakesPenWishes
        if let line, line.isEraser { return rub(on: canvas, line, isEnd: true) }
        paper?.onTrail?(nil)
        paper?.onErase?(nil, true)
        guard let line, let tool = canvas.tool as? PKInkingTool else { return drop() }
        lastLines[ObjectIdentifier(canvas)] = (line, tool)
        var found = Candidate(line: line, shape: line.isHeld ? shape : nil)
        if tool.inkType != .marker, line.isTap {
            found.isTap = true
        } else if found.shape == nil {
            found.scribble = scribble(line, on: canvas)
        }
        guard found.shape != nil || found.scribble != nil || found.isTap else { return drop() }
        candidates = (candidates + [found]).suffix(8)
        Task { [weak self, weak canvas] in
            // First the paper has to have the line, and the next one must not
            // be on its way: new paper would end it.
            for _ in 0..<200 {
                try? await Task.sleep(for: .milliseconds(25))
                guard let self, let canvas else { break }
                // It was only the first piece of a line.
                guard candidates.contains(where: { $0.line.start == line.start && $0.line.pieces == line.pieces }) else { return }
                guard !isWriting(), joins[ObjectIdentifier(canvas)] == nil, let stroke = canvas.drawing.strokes.last(where: line.isSame) else { continue }
                drop()
                guard let wish = wish(of: stroke, among: canvas.drawing.strokes) else { return }
                if (canvas as? any TakesPenWishes)?.onWish?(wish) != true, wish.gone.count > (wish.isCrossOut ? 1 : 0) {
                    canvas.replace(with: PKDrawing(strokes: wish.applied(to: canvas.drawing.strokes)), without: wish.isCrossOut ? stroke.mark : nil)
                    if wish.isCrossOut { (canvas.undoManager as? PenHistory)?.skipScribble { { true } } }
                }
                return
            }
            self?.drop()
        }
    }

    /// PencilKit lost this line together with its end. Nobody should have to
    /// write it a second time.
    private func bringBack(on canvas: PKCanvasView) {
        guard let last = lastLines.removeValue(forKey: ObjectIdentifier(canvas)), let stroke = last.line.stroke(with: last.tool) else { return }
        Task { [weak self, weak canvas] in
            for _ in 0..<200 {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, let canvas else { return }
                if isWriting() { continue }
                // It came after all.
                if canvas.drawing.strokes.contains(where: last.line.isSame) { return }
                return canvas.replace(with: PKDrawing(strokes: canvas.drawing.strokes + [stroke]))
            }
        }
    }

    /// `nil` for usual writing.
    func wish(of stroke: PKStroke, among ink: [PKStroke]) -> PenWish? {
        guard let found = candidates.last(where: { $0.line.isSame(stroke) }) else { return nil }
        if let shape = found.shape { return .clean(stroke, as: shape.stroke(like: stroke), isStraight: shape.isStraight) }
        if found.isTap { return .tap(stroke) }
        guard let scribble = found.scribble else { return nil }
        return .crossOut(stroke, scribble, gone: scribble.crossedOut(ink.filter { $0.path.creationDate < stroke.path.creationDate }))
    }
}

private extension CGPath {
    static func line(_ points: [CGPoint], width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        return path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
    }
}

private extension PenWish {
    var isCrossOut: Bool { if case .crossOut = self { true } else { false } }
}

private extension PenTrail.Line {
    var isTap: Bool {
        guard pieces == 1, end.timeIntervalSince(start) < 0.3, let first = points.first else { return false }
        return points.allSatisfy { hypot($0.x - first.x, $0.y - first.y) * scale <= 6 }
    }

    /// The line as ink, without how hard the pen was pressed.
    func stroke(with tool: PKInkingTool) -> PKStroke? {
        guard !points.isEmpty else { return nil }
        let step = max(end.timeIntervalSince(start), 0) / Double(points.count)
        return PKStroke(ink: PKInk(tool.inkType, color: tool.color), path: PKStrokePath(controlPoints: points.enumerated().map { number, place in
            PKStrokePoint(
                location: place, timeOffset: Double(number) * step, size: CGSize(width: tool.width, height: tool.width), opacity: 1, force: 1,
                azimuth: 0, altitude: .pi / 2
            )
        }, creationDate: start))
    }

    /// PencilKit draws the line a little smoother, and counts its time on its
    /// own.
    func isSame(_ stroke: PKStroke) -> Bool {
        let date = stroke.path.creationDate
        guard let first = points.first, date > start.addingTimeInterval(-1), date < end.addingTimeInterval(1) else { return false }
        var low = first, high = first
        for point in points {
            low = CGPoint(x: min(low.x, point.x), y: min(low.y, point.y))
            high = CGPoint(x: max(high.x, point.x), y: max(high.y, point.y))
        }
        let rect = stroke.renderBounds, near = 16 / scale + (stroke.path.first?.size.width ?? 0)
        return [rect.minX - low.x, rect.minY - low.y, rect.maxX - high.x, rect.maxY - high.y].allSatisfy { $0.magnitude <= near }
    }
}

package extension CleanShape {
    var isStraight: Bool { if case .path(let corners) = self { corners.count == 2 } else { false } }

    /// In the colour and with the width of a line that someone drew.
    func stroke(like old: PKStroke) -> PKStroke {
        let sizes = old.path.map(\.size).sorted { $0.width < $1.width }, size = sizes.isEmpty ? CGSize(width: 3, height: 3) : sizes[sizes.count / 2]
        let like = old.path.isEmpty ? nil : old.path[old.path.count / 2]
        var points: [PKStrokePoint] = []
        for piece in pieces {
            for (number, place) in piece.enumerated() {
                let point = PKStrokePoint(
                    location: place, timeOffset: Double(points.count) * 0.004, size: size, opacity: like?.opacity ?? 1, force: like?.force ?? 1,
                    azimuth: like?.azimuth ?? 0, altitude: like?.altitude ?? .pi / 2
                )
                // The line is drawn between its points. Only one that is there
                // three times makes a sharp corner.
                let isCorner = number == 0 || number == piece.count - 1
                points += Array(repeating: point, count: isCorner && !isRound ? 3 : 1)
            }
        }
        return PKStroke(ink: old.ink, path: PKStrokePath(controlPoints: points, creationDate: old.path.creationDate))
    }

    private var isRound: Bool { if case .ellipse = self { true } else { false } }
}

package extension Scribble {
    /// The older lines below it, also of a highlighter.
    func crossedOut(_ ink: [PKStroke]) -> [PKStroke] {
        var lines: [InkStroke] = [], owners: [Int] = []
        for (number, stroke) in ink.enumerated() where stroke.renderBounds.insetBy(dx: -40, dy: -40).intersects(bounds) {
            let own = stroke.ink.inkType == .marker ? [InkStroke(points: stroke.path.map { $0.location.applying(stroke.transform) })].compactMap(\.self)
                : InkStroke.strokes(of: stroke)
            lines += own
            owners += own.map { _ in number }
        }
        let gone = Dictionary(grouping: crossedOut(lines).map { owners[$0] }, by: \.self).mapValues(\.count)
        // Of a line that was rubbed out in parts, most has to lie below it.
        return gone.keys.sorted().filter { number in (gone[number] ?? 0) * 2 >= owners.count { $0 == number } }.map { ink[$0] }
    }
}

package extension PKDrawing {
    func without(_ line: PKStroke.Mark?) -> PKDrawing {
        guard let line, strokes.contains(where: { $0.mark == line }) else { return self }
        return PKDrawing(strokes: strokes.filter { $0.mark != line })
    }
}

extension PKCanvasView {
    /// How many lines are that new.
    fileprivate func inks(since: Date) -> Int { drawing.strokes.reversed().prefix { $0.path.creationDate >= since }.count }

    /// Lines that the pencil lost on the way become whole again.
    fileprivate func join(since: Date) {
        let ink = drawing.strokes, lines = PenCut.lines(ink.suffix(inks(since: since)), scale: zoomScale)
        guard let first = lines.firstIndex(where: { $0.count > 1 }) else { return }
        let fresh = lines[first...], pieces = fresh.reduce(0) { $0 + $1.count }, start = fresh[first][0].path.creationDate
        let old = Array(ink.dropLast(pieces)), whole = fresh.map(PKStroke.joined)
        replace(with: PKDrawing(strokes: old + whole))
        var bringBack: (() -> Void)?
        if whole.count > 1 {
            let others = PKDrawing(strokes: old + whole.dropLast())
            bringBack = { [weak self] in self?.replace(with: others) }
        }
        (undoManager as? PenHistory)?.join(pieces, isUndone: { [weak self] in self?.inks(since: start) == 0 }, others: bringBack)
    }

    /// A change by the app that “Undo” takes back.
    /// - Parameter scribble: the line that asked for it. It does not come back.
    func replace(with new: PKDrawing, without scribble: PKStroke.Mark? = nil) {
        let old = drawing.without(scribble)
        undoManager?.registerUndo(withTarget: self) { canvas in
            MainActor.assumeIsolated { canvas.replace(with: old, without: scribble) }
        }
        drawing = new
    }
}
