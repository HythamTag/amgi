//
//  FormulaPickerView.swift
//  SubjectsFeature
//

import UIKit

/// Lies over the pages while someone circles a formula, with pencil or finger.
final class FormulaPickerView: UIView {
    var onPick: ((CGRect) -> Void)?

    private let path = UIBezierPath()
    private let line = CAShapeLayer()

    init() {
        super.init(frame: .zero)
        backgroundColor = UIColor.black.withAlphaComponent(0.06)
        isMultipleTouchEnabled = false
        accessibilityIdentifier = "subjects.formulaPicker"
        line.fillColor = nil
        line.lineWidth = 3
        line.lineCap = .round
        line.lineDashPattern = [8, 6]
        layer.addSublayer(line)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        line.strokeColor = tintColor.cgColor
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self) else { return }
        line.strokeColor = tintColor.cgColor
        path.removeAllPoints()
        path.move(to: point)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let point = touches.first?.location(in: self), !path.isEmpty else { return }
        path.addLine(to: point)
        line.path = path.cgPath
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !path.isEmpty else { return }
        if let point = touches.first?.location(in: self) { path.addLine(to: point) }
        let rect = path.bounds
        clear()
        onPick?(rect)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        clear()
    }

    private func clear() {
        path.removeAllPoints()
        line.path = nil
    }
}
