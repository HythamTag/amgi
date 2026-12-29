//
//  WritingTools.swift
//  Handwriting
//

package import Foundation
package import Observation
package import PencilKit
package import UIKit

/// Two fingers tapped the paper, or three.
package struct HistoryTap: Equatable, Sendable {
    let id: Int
    package let isRedo: Bool
}

/// The pens on one screen: which paper they write on, and what can be undone
/// there.
@Observable @MainActor
package final class WritingTools {
    package enum Keys {
        package static let allowsFinger = "subjects.allowsFinger"
        package static let crossesOut = "pens.crossesOut"
        package static let cleansShapes = "pens.cleansShapes"
        package static let tapsUndo = "pens.tapsUndo"
        package static let knowsTaps = "pens.knowsTaps"
    }

    /// Room for the pen bar below the last line.
    package static let barHeight: CGFloat = 96

    package let box: PenBox
    package private(set) var allowsFinger: Bool
    /// Off while someone only reads: then there is no bar.
    package private(set) var isInUse = true
    package private(set) var canUndo = false
    package private(set) var canRedo = false
    /// The last tap that undid something. The bar shows it at its button.
    package private(set) var lastTap: HistoryTap?
    /// How often something was undone here.
    package private(set) var undoCount = 0
    /// Black ink is white there, and the pens in the bar show it.
    package private(set) var isOnDarkPaper = false

    /// The pen is down. Saving waits for it: a full page takes a moment to
    /// write, and the line under the pen would wait for that.
    ///
    /// PencilKit says nothing when a line is cancelled, such as by new paper
    /// under it. So the pen itself is asked too, or everything would wait
    /// forever.
    package var isWriting: Bool { isDown || wishes.isJoining }

    private var isDown: Bool {
        guard let down else { return false }
        switch down.drawingGestureRecognizer.state {
        case .began, .changed: lastMove = .now
        default: if Date.now.timeIntervalSince(lastMove) > Self.patience { lift() }
        }
        return self.down != nil
    }

    /// Something is in a frame or in the hand. Writing does not become type
    /// below the fingers.
    package var isHeld: Bool { holder != nil }
    /// Whose things they are. Without it nothing is held any more, so nothing
    /// waits forever.
    @ObservationIgnored package weak var holder: AnyObject?

    /// Nobody has written for a while, and the pencil is not on its way back.
    package var isResting: Bool { !isWriting && !isHeld && rest.left(at: .now) == 0 }

    /// Comes back when the pen rests. Every new line starts the wait again.
    /// - Parameter share: of the wait. After a part of it the readers can
    ///   begin, but the paper should not change yet.
    /// - Returns: `false` when the task was cancelled.
    @discardableResult
    package func rests(share: Double = 1) async -> Bool {
        while !Task.isCancelled {
            rest.wait = ReaderSettings.wait(defaults)
            let left = isWriting || isHeld ? 0.15 : rest.left(at: .now, share: share)
            if left <= 0 { return true }
            try? await Task.sleep(for: .seconds(max(left, 0.03)))
        }
        return false
    }

    /// The paper below the pen.
    @ObservationIgnored private weak var down: PKCanvasView?
    @ObservationIgnored private var lastMove = Date.distantPast
    @ObservationIgnored private var rest = PenRest()
    @ObservationIgnored let wishes: PenWishes
    @ObservationIgnored private lazy var hover = PenHover { [weak self] in self?.rest.hovers(at: .now) }
    /// Between the first touch and the first line.
    private static let patience: TimeInterval = 0.35
    /// After a line, before a tap counts.
    private static let pauseForTaps: TimeInterval = 0.4

    /// What the bar covers at the lower edge.
    package var room: CGFloat { isInUse ? Self.barHeight : 0 }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fingerKey: String
    @ObservationIgnored private let canvases = NSHashTable<PKCanvasView>.weakObjects()
    @ObservationIgnored private weak var active: PKCanvasView?
    @ObservationIgnored private var watching: HistoryWatch?

    package init(
        defaults: UserDefaults = .standard,
        supportsPencil: Bool = UIDevice.current.userInterfaceIdiom == .pad,
        fingerKey: String = Keys.allowsFinger
    ) {
        self.defaults = defaults
        self.fingerKey = fingerKey
        box = defaults === UserDefaults.standard ? .shared : PenBox(defaults: defaults)
        allowsFinger = defaults.object(forKey: fingerKey) as? Bool ?? !supportsPencil
        wishes = PenWishes(defaults: defaults)
        wishes.isWriting = { [weak self] in self?.isDown == true }
    }

    /// What a line was meant to do besides being there. `nil` for writing.
    package func wish(of line: PKStroke, among ink: [PKStroke]) -> PenWish? { wishes.wish(of: line, among: ink) }

    /// - Parameter takesTaps: `false` where the view around it hears the taps
    ///   that undo.
    package func attach(_ canvas: PKCanvasView, takesTaps: Bool = true) {
        canvases.add(canvas)
        canvas.drawingPolicy = allowsFinger ? .anyInput : .pencilOnly
        box.attach(canvas)
        hover.watch(canvas)
        wishes.watch(canvas)
        if takesTaps { takeTaps(on: canvas) }
    }

    /// The pens follow the paper that is written on.
    package func activate(_ canvas: PKCanvasView) {
        active = canvas
        box.activate(canvas)
        if watching?.history !== canvas.undoManager {
            watching = canvas.undoManager.map { HistoryWatch($0) { [weak self] in self?.lookAtHistory() } }
        }
        lookAtHistory()
        let isDark = (canvas.overrideUserInterfaceStyle == .unspecified ? canvas.traitCollection.userInterfaceStyle : canvas.overrideUserInterfaceStyle) == .dark
        if isOnDarkPaper != isDark { isOnDarkPaper = isDark }
    }

    /// Puts the eraser and the lasso away.
    package func takePen() {
        if case .pen = box.held { return }
        box.hold(.pen(box.pen.id))
    }

    /// Like `takePen`, but a highlighter writes nothing that can be read.
    package func takeWritingPen() {
        if case .pen(let id) = box.held, box.pen(id)?.kind != .marker { return }
        let pen = box.pen.kind == .marker ? box.pens.first { $0.kind != .marker } : box.pen
        if let pen { box.hold(.pen(pen.id)) }
    }

    package func isActive(_ canvas: PKCanvasView) -> Bool { active === canvas }

    package func isWriting(on canvas: PKCanvasView) -> Bool { isDown && down === canvas }

    /// Who writes doesn't type any more.
    package func began(on canvas: PKCanvasView) {
        down = canvas
        lastMove = .now
        rest.comesDown(at: .now)
        activate(canvas)
        if !canvas.isFirstResponder { canvas.window?.endEditing(true) }
    }

    private func lift() {
        guard down != nil else { return }
        down = nil
        rest.goesUp(at: .now)
    }

    package func ended() {
        lift()
        guard box.held == .eraser, box.eraser.givesBackPen else { return }
        // First the paper has to take away what was touched.
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            if !isDown { box.ended() }
        }
    }

    package func setInUse(_ new: Bool) {
        if new != isInUse { isInUse = new }
    }

    package func setAllowsFinger(_ new: Bool) {
        allowsFinger = new
        defaults.set(new, forKey: fingerKey)
        for canvas in canvases.allObjects { canvas.drawingPolicy = new ? .anyInput : .pencilOnly }
    }

    // MARK: Undo

    package func undo() {
        undoCount += 1
        active?.undoManager?.undo()
        lookAtHistory()
    }

    package func redo() {
        active?.undoManager?.redo()
        lookAtHistory()
    }

    /// Two fingers that tap the paper undo, three redo. Never while someone
    /// writes: then it is the hand that lies down.
    /// - Parameter isPossible: such as not while the keyboard is there.
    package func takeTaps(on paper: UIView, where isPossible: @escaping () -> Bool = { true }) {
        // Asking twice for the same paper changes nothing.
        guard paper.gestureRecognizers?.contains(where: { $0 is FingerTapRecognizer }) != true else { return }
        let taps = FingerTapRecognizer { [weak self] in self?.tapped(with: $0) }
        taps.isPossible = { [weak self] in
            guard let self, defaults.object(forKey: Keys.tapsUndo) as? Bool ?? true else { return false }
            return !isWriting && rest.sinceLine(at: .now) > Self.pauseForTaps && isPossible()
        }
        paper.addGestureRecognizer(taps)
    }

    private func tapped(with fingers: Int) {
        lookAtHistory()
        let isRedo = fingers == 3
        guard isRedo ? canRedo : canUndo else { return }
        if isRedo { redo() } else { undo() }
        lastTap = HistoryTap(id: (lastTap?.id ?? 0) + 1, isRedo: isRedo)
        defaults.set(true, forKey: Keys.knowsTaps)
    }

    /// Also after another page or card came onto the same paper.
    package func lookAtHistory() {
        let history = active?.undoManager
        let undo = history?.canUndo == true, redo = history?.canRedo == true
        if canUndo != undo { canUndo = undo }
        if canRedo != redo { canRedo = redo }
    }
}

/// Tells when something can be undone that couldn't before.
@MainActor
private final class HistoryWatch {
    private(set) weak var history: UndoManager?
    private var signs: [any NSObjectProtocol] = []

    init(_ history: UndoManager, onChange: @escaping @MainActor () -> Void) {
        self.history = history
        let names: [Notification.Name] = [.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange]
        signs = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: history, queue: nil) { _ in
                // The group is on the list only when it is quite closed.
                Task { @MainActor in onChange() }
            }
        }
    }

    isolated deinit { for sign in signs { NotificationCenter.default.removeObserver(sign) } }
}
