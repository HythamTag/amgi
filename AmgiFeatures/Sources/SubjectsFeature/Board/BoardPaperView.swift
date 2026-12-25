//
//  BoardPaperView.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// The pattern below a board. A picture of the whole board would be far too
/// large, so the screen repeats one line or one row of dots.
final class BoardPaperView: UIView {
    private struct Look: Equatable {
        var pattern: BoardPattern
        var tint: PaperTint
        var scale: CGFloat
        var size: CGSize
    }

    private var look: Look?

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// `visible` is the screen in the coordinates of the superview, which is
    /// the board at `scale`. During a pinch `pinch` is not 1.
    func show(_ paper: Paper, scale: CGFloat, pinch: CGFloat, visible: CGRect) {
        let pattern = BoardPattern(paper, scale: scale, pinch: pinch)
        let window = pattern.window(visible: visible, current: look?.pattern == pattern ? frame : .zero)
        if window != frame { frame = window }
        let new = Look(pattern: pattern, tint: paper.tint, scale: scale, size: window.size)
        guard new != look else { return }
        look = new
        draw(new)
    }

    private func draw(_ look: Look) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        for lines in look.pattern.lines {
            let colour = look.tint.color(of: lines.ink).cgColor
            if lines.isDots {
                let row = CAShapeLayer()
                let path = CGMutablePath()
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: look.size.width, y: 0))
                row.contentsScale = max(traitCollection.displayScale, 1)
                row.path = path
                row.strokeColor = colour
                row.lineWidth = min(max(3.2 * look.scale, 1.8), 8)
                row.lineCap = .round
                row.lineDashPattern = [0, NSNumber(value: Double(lines.step))]
                layer.addSublayer(repeated(row, count: look.size.height / lines.step, by: CGSize(width: 0, height: lines.step)))
            } else {
                let width = min(max(1.3 * look.scale, 0.8), 4)
                let row = CALayer()
                row.backgroundColor = colour
                row.frame = CGRect(x: 0, y: -width / 2, width: look.size.width, height: width)
                layer.addSublayer(repeated(row, count: look.size.height / lines.step, by: CGSize(width: 0, height: lines.step)))
                guard lines.hasColumns else { continue }
                let column = CALayer()
                column.backgroundColor = colour
                column.frame = CGRect(x: -width / 2, y: 0, width: width, height: look.size.height)
                layer.addSublayer(repeated(column, count: look.size.width / lines.step, by: CGSize(width: lines.step, height: 0)))
            }
        }
    }

    private func repeated(_ one: CALayer, count: CGFloat, by step: CGSize) -> CALayer {
        let all = CAReplicatorLayer()
        all.instanceCount = Int(count.rounded(.up)) + 1
        all.instanceTransform = CATransform3DMakeTranslation(step.width, step.height, 0)
        all.addSublayer(one)
        return all
    }
}
