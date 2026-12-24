//
//  InkModel.swift
//  ReviewFeature
//

import AnkiKit
import AppCore
import Foundation
import Observation
import PencilKit
import UIKit
import Theme

/// Where the pencil writes.
enum InkPlacement: String {
    case off
    case page
    case card
}

/// What a canvas needs to show. `generation` rises only when the app replaces
/// the ink (next card, undone review), never for the user's own strokes.
struct InkCanvasState: Equatable {
    var allowsFinger: Bool
    var isVisible: Bool
    var showsPalette: Bool
    var style: UIUserInterfaceStyle
    var generation: Int
}

@Observable @MainActor
final class InkModel {
    /// Room the system palette needs below the answer buttons.
    static let paletteHeight: CGFloat = 96

    private(set) var placement: InkPlacement
    private(set) var allowsFinger: Bool
    /// `nil` until the first stroke: the palette stays away from people who
    /// review without a pencil, and appears by itself for those who write.
    private var palettePreference: Bool?
    private(set) var generation = 0
    /// Not observed: a stroke must never make SwiftUI draw the card again.
    @ObservationIgnored private var notebook = InkNotebook()

    @ObservationIgnored private var lastPlacement: InkPlacement
    @ObservationIgnored private let defaults: UserDefaults
    /// One palette for both surfaces, so the pen stays the same when the place
    /// of writing changes.
    @ObservationIgnored private(set) lazy var picker: PKToolPicker = makePicker()
    @ObservationIgnored private weak var activeCanvas: InkCanvasView?

    var showsPalette: Bool { placement != .off && palettePreference == true }

    init(
        defaults: UserDefaults = .standard,
        supportsPencil: Bool = UIDevice.current.userInterfaceIdiom == .pad
    ) {
        self.defaults = defaults
        let stored = defaults.string(forKey: ReviewPreferences.Keys.inkPlacement).flatMap(InkPlacement.init(rawValue:))
        let last = defaults.string(forKey: ReviewPreferences.Keys.inkLastPlacement).flatMap(InkPlacement.init(rawValue:))
        placement = stored ?? (supportsPencil ? .card : .off)
        lastPlacement = last ?? .card
        allowsFinger = defaults.bool(forKey: ReviewPreferences.Keys.inkAllowsFinger)
        palettePreference = defaults.object(forKey: ReviewPreferences.Keys.inkShowsPalette) as? Bool
    }

    // MARK: Settings

    func setPlacement(_ newValue: InkPlacement) {
        placement = newValue
        defaults.set(newValue.rawValue, forKey: ReviewPreferences.Keys.inkPlacement)
        guard newValue != .off else { return }
        lastPlacement = newValue
        defaults.set(newValue.rawValue, forKey: ReviewPreferences.Keys.inkLastPlacement)
        setShowsPalette(true)
    }

    /// The toolbar button: brings the palette up or puts it away. Writing
    /// itself stays on, as it does in Notes.
    func togglePalette() {
        if placement == .off {
            setPlacement(lastPlacement)
        } else {
            setShowsPalette(!showsPalette)
        }
    }

    func setAllowsFinger(_ newValue: Bool) {
        allowsFinger = newValue
        defaults.set(newValue, forKey: ReviewPreferences.Keys.inkAllowsFinger)
    }

    private func setShowsPalette(_ newValue: Bool) {
        palettePreference = newValue
        defaults.set(newValue, forKey: ReviewPreferences.Keys.inkShowsPalette)
    }

    private func makePicker() -> PKToolPicker {
        let picker = PKToolPicker()
        picker.stateAutosaveName = "AmgiReview"
        // The choice lives in the reviewer's own menu, next to the placement.
        picker.showsDrawingPolicyControls = false
        let clear = UIAction(title: L("Clear Writing"), image: UIImage(systemName: "trash")) { [weak self] _ in
            self?.clear()
        }
        picker.accessoryItem = UIBarButtonItem(primaryAction: clear)
        return picker
    }

    // MARK: Ink

    func drawing(on surface: InkSurface) -> PKDrawing { notebook[surface] }

    func record(_ drawing: PKDrawing, on surface: InkSurface) {
        notebook[surface] = drawing
    }

    func strokeEnded(on canvas: InkCanvasView) {
        activeCanvas = canvas
        if palettePreference == nil { setShowsPalette(true) }
    }

    func activate(_ canvas: InkCanvasView) {
        activeCanvas = canvas
    }

    func clear() {
        activeCanvas?.replaceInk(with: PKDrawing())
    }

    func move(to position: InkNotebook.Position) {
        if notebook.move(to: position) { generation += 1 }
    }

    func canvasState(for surface: InkSurface, style: UIUserInterfaceStyle = .unspecified) -> InkCanvasState {
        let isVisible = surface == .page ? placement == .page : placement == .card
        return InkCanvasState(
            allowsFinger: allowsFinger,
            isVisible: isVisible,
            showsPalette: isVisible && showsPalette,
            style: style,
            generation: generation
        )
    }
}
