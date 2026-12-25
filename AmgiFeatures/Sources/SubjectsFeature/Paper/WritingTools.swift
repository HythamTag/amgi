//
//  WritingTools.swift
//  SubjectsFeature
//

import Foundation
import Observation
import PencilKit
import UIKit

/// One palette for all paper on screen, so the pen stays the same when the
/// writing moves from a slide to its derivation.
@Observable @MainActor
package final class WritingTools {
    package enum Keys {
        static let showsPalette = "subjects.showsPalette"
        package static let allowsFinger = "subjects.allowsFinger"
    }

    /// Room for the palette below the last line.
    static let paletteHeight: CGFloat = 120

    private(set) var showsPalette: Bool
    private(set) var allowsFinger: Bool

    /// The pen is down. Saving waits for it: a full page takes a moment to
    /// write, and the line under the pen would wait for that.
    @ObservationIgnored var isWriting = false

    /// Off while someone only reads: then there is no palette.
    @ObservationIgnored private var isInUse = true
    private var paletteIsVisible: Bool { showsPalette && isInUse }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private lazy var picker: PKToolPicker = makePicker()
    @ObservationIgnored private let canvases = NSHashTable<PaperCanvasView>.weakObjects()
    @ObservationIgnored private weak var active: PaperCanvasView?

    init(
        defaults: UserDefaults = .standard,
        supportsPencil: Bool = UIDevice.current.userInterfaceIdiom == .pad
    ) {
        self.defaults = defaults
        showsPalette = defaults.object(forKey: Keys.showsPalette) as? Bool ?? true
        allowsFinger = defaults.object(forKey: Keys.allowsFinger) as? Bool ?? !supportsPencil
    }

    private func makePicker() -> PKToolPicker {
        let picker = PKToolPicker()
        picker.stateAutosaveName = "AmgiSubjects"
        // The choice is in the document's own menu.
        picker.showsDrawingPolicyControls = false
        // Paper keeps its colour in every theme.
        picker.colorUserInterfaceStyle = .light
        return picker
    }

    func attach(_ canvas: PaperCanvasView) {
        canvases.add(canvas)
        canvas.drawingPolicy = allowsFinger ? .anyInput : .pencilOnly
        canvas.tool = picker.selectedTool
        picker.addObserver(canvas)
        picker.setVisible(paletteIsVisible, forFirstResponder: canvas)
    }

    /// The palette follows the paper that is written on.
    func activate(_ canvas: PaperCanvasView) {
        active = canvas
        // The colours in the palette look as they will on this paper.
        let style: UIUserInterfaceStyle = canvas.isOnDarkPaper ? .dark : .light
        if picker.colorUserInterfaceStyle != style { picker.colorUserInterfaceStyle = style }
        if paletteIsVisible, !canvas.isFirstResponder, canvas.window != nil { canvas.becomeFirstResponder() }
    }

    func isActive(_ canvas: PaperCanvasView) -> Bool { active === canvas }

    func togglePalette() {
        showsPalette.toggle()
        defaults.set(showsPalette, forKey: Keys.showsPalette)
        updatePalette()
    }

    func setInUse(_ newValue: Bool) {
        guard newValue != isInUse else { return }
        isInUse = newValue
        updatePalette()
    }

    private func updatePalette() {
        for canvas in canvases.allObjects { picker.setVisible(paletteIsVisible, forFirstResponder: canvas) }
        if paletteIsVisible {
            active?.becomeFirstResponder()
        } else {
            active?.resignFirstResponder()
        }
    }

    func setAllowsFinger(_ newValue: Bool) {
        allowsFinger = newValue
        defaults.set(newValue, forKey: Keys.allowsFinger)
        for canvas in canvases.allObjects { canvas.drawingPolicy = newValue ? .anyInput : .pencilOnly }
    }

    func undo() { active?.undoManager?.undo() }
    func redo() { active?.undoManager?.redo() }
}
