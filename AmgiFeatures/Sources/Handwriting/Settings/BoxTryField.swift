//
//  BoxTryField.swift
//  Handwriting
//

package import SwiftUI
import Theme
import UIKit

/// A piece of paper to try how a box has to be drawn.
package struct BoxTryField: View {
    let care: BoxCare
    @State private var result: Bool?
    @Environment(\.palette) private var palette

    package init(care: BoxCare) { self.care = care }

    package var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Paper(care: care) { result = $0 }
                .frame(height: 170)
                .clipShape(.rect(cornerRadius: AmgiRadius.inset))
                .accessibilityLabel(L("Paper to try it"))
                .accessibilityIdentifier("settings.boxTry")
            Label(words, systemImage: result == true ? "checkmark.circle.fill" : result == false ? "scribble" : "rectangle.dashed")
                .amgiFont(.caption)
                .foregroundStyle(result == true ? palette.accent : palette.textSecondary)
        }
        .padding(.vertical, AmgiSpacing.xs)
        .onChange(of: care) { result = nil }
    }

    private var words: String {
        switch result {
        case nil: L("Draw a box here")
        case true?: L("This becomes a box")
        case false?: L("This stays writing")
        }
    }

    private struct Paper: UIViewRepresentable {
        let care: BoxCare
        let onResult: (Bool) -> Void

        func makeUIView(context: Context) -> BoxTryPaper { BoxTryPaper() }

        func updateUIView(_ view: BoxTryPaper, context: Context) {
            view.onResult = onResult
            if view.care != care {
                view.care = care
                view.clear()
            }
        }
    }
}

final class BoxTryPaper: UIView, UIGestureRecognizerDelegate {
    var care = BoxCare.normal
    var onResult: (Bool) -> Void = { _ in }

    private let ink = CAShapeLayer(), box = CAShapeLayer()
    private var lines: [[CGPoint]] = []
    private var lastMove = Date.distantPast
    /// A box has four sides at most.
    private static let mostLines = 4

    init() {
        super.init(frame: .zero)
        backgroundColor = .white
        for layer in [box, ink] {
            layer.fillColor = nil
            layer.lineWidth = 2.5
            layer.lineCap = .round
            layer.lineJoin = .round
            self.layer.addSublayer(layer)
        }
        ink.strokeColor = UIColor.black.cgColor
        // At once, so that the list below does not scroll.
        let pen = UILongPressGestureRecognizer(target: self, action: #selector(penMoved(_:)))
        pen.minimumPressDuration = 0
        pen.allowableMovement = .greatestFiniteMagnitude
        addGestureRecognizer(pen)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        box.strokeColor = tintColor.cgColor
        box.fillColor = tintColor.withAlphaComponent(0.1).cgColor
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        tintColorDidChange()
    }

    func clear() {
        lines = []
        ink.path = nil
        box.path = nil
    }

    @objc private func penMoved(_ pen: UILongPressGestureRecognizer) {
        let point = pen.location(in: self)
        switch pen.state {
        case .began:
            if box.path != nil || lines.count == Self.mostLines { clear() }
            lines.append([point])
            lastMove = .now
        case .changed:
            guard let last = lines.last?.last else { return }
            let far = hypot(point.x - last.x, point.y - last.y)
            // A hand is never quite still.
            guard far > 2 else { return }
            lastMove = .now
            // With points close to each other, as on a map.
            let steps = max(Int((far / 3).rounded(.up)), 1)
            for step in 1...steps {
                let part = CGFloat(step) / CGFloat(steps)
                lines[lines.count - 1].append(CGPoint(x: last.x + (point.x - last.x) * part, y: last.y + (point.y - last.y) * part))
            }
            show()
        case .ended: judge(isStill: Date.now.timeIntervalSince(lastMove) >= 0.4)
        case .cancelled, .failed: clear()
        default: break
        }
    }

    private func judge(isStill: Bool) {
        guard care != .careful || isStill else { return onResult(false) }
        for count in 1...max(lines.count, 1) {
            guard let rect = DrawnBox.rect(of: Array(lines.suffix(count)), scale: 1, care: care) else { continue }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            box.path = UIBezierPath(roundedRect: rect, cornerRadius: AmgiRadius.inset).cgPath
            ink.path = nil
            CATransaction.commit()
            return onResult(true)
        }
        onResult(false)
    }

    private func show() {
        let path = UIBezierPath()
        for line in lines {
            for (number, point) in line.enumerated() { number == 0 ? path.move(to: point) : path.addLine(to: point) }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ink.path = path.cgPath
        CATransaction.commit()
    }
}
