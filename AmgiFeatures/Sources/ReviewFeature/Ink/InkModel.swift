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

/// Where writing is switched on.
enum InkPlacement: String {
    case off
    case page
    case card
}

enum InkColor: String, CaseIterable, Identifiable {
    case black
    case blue
    case red
    case green

    var id: String { rawValue }

    /// PencilKit shows black ink as white on dark paper by itself.
    var uiColor: UIColor {
        switch self {
        case .black: .black
        case .blue: .systemBlue
        case .red: .systemRed
        case .green: .systemGreen
        }
    }
}

enum InkTool: Equatable {
    case pen(InkColor)
    case eraser

    static let penWidth: CGFloat = 3

    @MainActor var pencilKitTool: any PKTool {
        switch self {
        case .pen(let color): PKInkingTool(.pen, color: color.uiColor, width: Self.penWidth)
        case .eraser: PKEraserTool(.vector)
        }
    }
}

/// What a canvas needs to show. `generation` rises only when the app replaces
/// the ink (undo, redo, clear, next card), never for the user's own strokes.
struct InkCanvasState: Equatable {
    var tool: InkTool
    var allowsFinger: Bool
    var isVisible: Bool
    var style: UIUserInterfaceStyle
    var generation: Int
}

@Observable @MainActor
final class InkModel {
    private(set) var placement: InkPlacement
    private(set) var tool: InkTool = .pen(.black)
    private(set) var allowsFinger: Bool
    private(set) var generation = 0
    private var notebook = InkNotebook()

    @ObservationIgnored private var lastColor: InkColor = .black
    @ObservationIgnored private var lastPlacement: InkPlacement
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.string(forKey: ReviewPreferences.Keys.inkPlacement).flatMap(InkPlacement.init(rawValue:))
        let last = defaults.string(forKey: ReviewPreferences.Keys.inkLastPlacement).flatMap(InkPlacement.init(rawValue:))
        placement = stored ?? .off
        lastPlacement = last ?? .page
        allowsFinger = defaults.bool(forKey: ReviewPreferences.Keys.inkAllowsFinger)
    }

    // MARK: Settings

    func setPlacement(_ newValue: InkPlacement) {
        placement = newValue
        defaults.set(newValue.rawValue, forKey: ReviewPreferences.Keys.inkPlacement)
        guard newValue != .off else { return }
        lastPlacement = newValue
        defaults.set(newValue.rawValue, forKey: ReviewPreferences.Keys.inkLastPlacement)
    }

    func toggle() {
        setPlacement(placement == .off ? lastPlacement : .off)
    }

    func setAllowsFinger(_ newValue: Bool) {
        allowsFinger = newValue
        defaults.set(newValue, forKey: ReviewPreferences.Keys.inkAllowsFinger)
    }

    func select(_ newTool: InkTool) {
        tool = newTool
        if case .pen(let color) = newTool { lastColor = color }
    }

    func toggleEraser() {
        select(tool == .eraser ? .pen(lastColor) : .eraser)
    }

    // MARK: Ink

    func sheet(on surface: InkSurface) -> InkSheet { notebook[surface] }

    func record(_ drawing: PKDrawing, on surface: InkSurface) {
        notebook[surface].record(drawing)
    }

    func undo(on surface: InkSurface) {
        notebook[surface].undo()
        generation += 1
    }

    func redo(on surface: InkSurface) {
        notebook[surface].redo()
        generation += 1
    }

    func clear(_ surface: InkSurface) {
        notebook[surface].clear()
        generation += 1
    }

    func move(to position: InkNotebook.Position) {
        if notebook.move(to: position) { generation += 1 }
    }

    func canvasState(for surface: InkSurface, style: UIUserInterfaceStyle = .unspecified) -> InkCanvasState {
        InkCanvasState(
            tool: tool,
            allowsFinger: allowsFinger,
            isVisible: surface == .page ? placement == .page : placement == .card,
            style: style,
            generation: generation
        )
    }
}
