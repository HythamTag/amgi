//
//  BoardView.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Theme

/// The part of a board on screen.
struct BoardView: Codable, Equatable, Sendable {
    /// In the coordinates of `PaperLayout`.
    var center: CGPoint
    /// 1 is as large as a page of a notebook.
    var zoom: CGFloat

    /// Everything smaller could not be read.
    static let smallest: CGFloat = 0.2
    static let largest: CGFloat = 5
    private static let steps: [CGFloat] = [smallest, 0.35, 0.5, 0.7, 1, 1.4, 2, 3, largest]

    /// What the buttons "+" and "−" lead to.
    static func step(from zoom: CGFloat, larger: Bool) -> CGFloat {
        larger ? steps.first { $0 > zoom * 1.02 } ?? largest : steps.last { $0 < zoom / 1.02 } ?? smallest
    }

    /// The whole of `rect` in the middle of the screen, as large as `zoom` if
    /// it fits.
    static func around(_ rect: CGRect, screen: CGSize, zoom: CGFloat) -> BoardView {
        let base = screen.width / PaperLayout.screenWidth
        guard base > 0 else { return BoardView(center: CGPoint(x: rect.midX, y: rect.midY), zoom: zoom) }
        // The bars above and below need some room too.
        let fitting = min(
            screen.width * 0.92 / (max(rect.width, 1) * base), screen.height * 0.72 / (max(rect.height, 1) * base)
        )
        return BoardView(center: CGPoint(x: rect.midX, y: rect.midY), zoom: max(min(zoom, fitting), smallest))
    }
}

enum BoardZoom: Equatable {
    case to(CGFloat)
    /// Everything that is on the board.
    case all
}

/// Which lines or dots of a pattern a screen shows.
struct BoardPattern: Equatable, Sendable {
    struct Lines: Equatable, Sendable {
        /// Between two of them, on screen.
        var step: CGFloat
        var ink: PaperInk
        var isDots = false
        var hasColumns = true
    }

    private(set) var lines: [Lines] = []

    /// From far away some are left out: closer than this they would be one
    /// grey wall.
    private static let nearest: CGFloat = 18

    /// `pinch` is how much larger the screen shows it for the moment. The
    /// lines stay the same ones until some have to go or come back.
    init(_ paper: Paper, scale: CGFloat, pinch: CGFloat = 1) {
        guard scale > 0, pinch > 0 else { return }
        var step = max(CGFloat(paper.distance), 1) * PaperPrint.millimetre * scale
        while step * pinch < Self.nearest { step *= 2 }
        switch paper.pattern {
        case .empty: break
        case .lines, .margin: lines = [Lines(step: step, ink: .line, hasColumns: false)]
        case .squares: lines = [Lines(step: step, ink: .line)]
        case .smallSquares: lines = [Lines(step: step / 2, ink: .fine), Lines(step: step, ink: .line)]
        case .dots: lines = [Lines(step: step, ink: .strong, isDots: true)]
        }
    }

    /// The largest step: all lines repeat after it.
    var step: CGFloat { lines.map(\.step).max() ?? 0 }

    /// The part of the board that gets lines: more than the screen, so that it
    /// can stay for a while, and it starts on a line. Then a line is always at
    /// the same place on the paper.
    func window(visible: CGRect, current: CGRect) -> CGRect {
        guard step > 0, visible.width > 0, visible.height > 0 else { return visible }
        func start(_ value: CGFloat) -> CGFloat { (value / step).rounded(.down) * step }
        func length(_ value: CGFloat) -> CGFloat { ((value * 1.5) / step).rounded(.up) * step + step }
        // After a pinch it can be far larger than needed.
        let isLarge = current.width > length(visible.width) * 1.7 || current.height > length(visible.height) * 1.7
        if !isLarge, current.contains(visible) { return current }
        return CGRect(
            x: start(visible.minX - visible.width * 0.25), y: start(visible.minY - visible.height * 0.25),
            width: length(visible.width), height: length(visible.height)
        )
    }
}
