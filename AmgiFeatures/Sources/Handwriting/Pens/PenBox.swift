//
//  PenBox.swift
//  Handwriting
//

package import Foundation
package import Observation
package import PencilKit

/// The pens of the whole app: the same ones on slides, in notebooks, on cards
/// and in exams.
@Observable @MainActor
package final class PenBox {
    package enum Held: Hashable {
        case pen(Pen.ID), eraser, lasso
    }

    package static let shared = PenBox()
    package static let mostPens = 12

    package private(set) var pens: [Pen]
    package private(set) var held: Held
    package private(set) var eraser: Eraser
    package private(set) var hasRuler = false
    /// Put away, so that the whole page can be seen.
    package private(set) var isSmall: Bool

    /// The pen to go back to after the eraser.
    @ObservationIgnored private var lastPen: Pen.ID
    /// What was in the hand before this.
    @ObservationIgnored private var before: Held?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let canvases = NSHashTable<PKCanvasView>.weakObjects()
    /// The paper that is written on. Only it shows the ruler.
    @ObservationIgnored private weak var active: PKCanvasView?
    /// Someone writes, and has another pen in the hand already.
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// The tests have no pencil, so they have their own answer.
    @ObservationIgnored var isInLine: (PKCanvasView) -> Bool = { $0.isInLine }

    private struct Content: Codable {
        var pens: [Pen]
        var held: Pen.ID
        var eraser: Eraser
        var isSmall: Bool
    }

    private static let key = "pens.box"

    package init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let old = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Content.self, from: $0) }
        let pens = old.map(\.pens).flatMap { $0.isEmpty ? nil : $0 } ?? Pen.usual
        let pen = pens.first { $0.id == old?.held } ?? pens[0]
        self.pens = pens
        held = .pen(pen.id)
        lastPen = pen.id
        eraser = old?.eraser ?? Eraser()
        isSmall = old?.isSmall ?? false
    }

    // MARK: In the hand

    package var tool: any PKTool {
        switch held {
        case .pen(let id): (pen(id) ?? pens[0]).tool
        case .eraser: eraser.tool
        case .lasso: PKLassoTool()
        }
    }

    /// The pen in the hand, or the one that comes back after the eraser.
    package var pen: Pen { pen(lastPen) ?? pens[0] }

    package func pen(_ id: Pen.ID) -> Pen? { pens.first { $0.id == id } }

    package func hold(_ new: Held) {
        guard new != held else { return }
        before = held
        held = new
        if case .pen(let id) = new { lastPen = id }
        changed()
    }

    /// Two taps on the pencil: the eraser, and with two more the pen again.
    package func switchEraser() { hold(held == .eraser ? .pen(pen.id) : .eraser) }

    package func switchBack() {
        if case .pen(let id) = before, pen(id) == nil { before = nil }
        hold(before ?? .eraser)
    }

    /// Something was written or erased.
    package func ended() {
        if held == .eraser, eraser.givesBackPen { hold(.pen(pen.id)) }
    }

    // MARK: The bar

    package func change(_ new: Pen) {
        guard let index = pens.firstIndex(where: { $0.id == new.id }), pens[index] != new else { return }
        pens[index] = new
        changed()
    }

    package func change(_ new: Eraser) {
        guard new != eraser else { return }
        eraser = new
        changed()
    }

    package var canAdd: Bool { pens.count < Self.mostPens }

    /// Beside the last one, in a colour that is not there yet.
    @discardableResult
    package func add(like old: Pen? = nil) -> Pen {
        let old = old ?? pen
        var new = Pen(like: old)
        let used = Set(pens.filter { $0.kind == old.kind }.map(\.colour))
        if let free = old.kind.colours.first(where: { !used.contains($0.hex) }) { new.colour = free.hex }
        guard canAdd else { return old }
        pens.insert(new, at: (pens.firstIndex { $0.id == old.id } ?? pens.count - 1) + 1)
        hold(.pen(new.id))
        return new
    }

    package func remove(_ id: Pen.ID) {
        guard pens.count > 1, let index = pens.firstIndex(where: { $0.id == id }) else { return }
        pens.remove(at: index)
        if lastPen == id { lastPen = pens[min(index, pens.count - 1)].id }
        if held == .pen(id) { held = .pen(lastPen) }
        changed()
    }

    /// - Parameter steps: to the right, or to the left when negative.
    package func move(_ id: Pen.ID, by steps: Int) {
        guard let index = pens.firstIndex(where: { $0.id == id }) else { return }
        let pen = pens.remove(at: index)
        pens.insert(pen, at: min(max(index + steps, 0), pens.count))
        changed()
    }

    package func setSmall(_ new: Bool) {
        guard new != isSmall else { return }
        isSmall = new
        save()
    }

    package func toggleRuler() {
        hasRuler.toggle()
        active?.isRulerActive = hasRuler
    }

    // MARK: Paper

    package func attach(_ canvas: PKCanvasView) {
        canvases.add(canvas)
        if isInLine(canvas) { handOut() } else { canvas.tool = tool }
    }

    package func activate(_ canvas: PKCanvasView) {
        guard canvas !== active else { return }
        if active?.isRulerActive == true { active?.isRulerActive = false }
        active = canvas
        if canvas.isRulerActive != hasRuler { canvas.isRulerActive = hasRuler }
    }

    private func changed() {
        handOut()
        save()
    }

    /// Every paper gets what is in the hand. One that is written on gets it
    /// after the line: with a new pen in the middle of it, PencilKit doesn't
    /// find the end of the line any more.
    private func handOut() {
        let tool = tool
        for canvas in canvases.allObjects where !isInLine(canvas) { canvas.tool = tool }
        guard waiting == nil, isAnyInLine else { return }
        waiting = Task { [weak self] in
            repeat { try? await Task.sleep(for: .milliseconds(30)) } while self?.isAnyInLine == true
            self?.waiting = nil
            self?.handOut()
        }
    }

    private var isAnyInLine: Bool { canvases.allObjects.contains(where: isInLine) }

    private func save() {
        let content = Content(pens: pens, held: lastPen, eraser: eraser, isSmall: isSmall)
        guard let data = try? JSONEncoder().encode(content) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
