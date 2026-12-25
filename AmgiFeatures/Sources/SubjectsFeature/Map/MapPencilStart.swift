//
//  MapPencilStart.swift
//  SubjectsFeature
//

import PencilKit
import UIKit

/// The first line of a pencil while someone arranges a map. Nobody has to
/// change to writing before: the line is there, and the pen goes on.
@MainActor
final class MapPencilStart {
    private let wet = CAShapeLayer()
    private var points: [(place: CGPoint, time: TimeInterval)] = []
    private var start = Date.now
    private var tool: PKInkingTool?

    init() {
        wet.fillColor = nil
        wet.lineCap = .round
        wet.lineJoin = .round
        wet.zPosition = 200_000
    }

    func begin(at place: CGPoint, tool: any PKTool, scale: CGFloat, in view: UIView) {
        self.tool = tool as? PKInkingTool
        start = .now
        points = [(place, 0)]
        wet.strokeColor = self.tool?.color.cgColor
        wet.lineWidth = max((self.tool?.width ?? 0) * scale, 1)
        wet.path = nil
        view.layer.addSublayer(wet)
    }

    func move(to place: CGPoint) {
        points.append((place, Date.now.timeIntervalSince(start)))
        let path = CGMutablePath()
        path.addLines(between: points.map(\.place))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wet.path = path
        CATransaction.commit()
    }

    /// The line on the paper, or `nil` when the pen was an eraser.
    func end(scale: CGFloat) -> PKStroke? {
        defer { cancel() }
        guard let tool, scale > 0, points.count > 1 else { return nil }
        let size = CGSize(width: tool.width, height: tool.width)
        let path = PKStrokePath(controlPoints: points.map { point in
            PKStrokePoint(
                location: CGPoint(x: point.place.x / scale, y: point.place.y / scale), timeOffset: point.time, size: size, opacity: 1, force: 1,
                azimuth: 0, altitude: .pi / 2
            )
        }, creationDate: start)
        return PKStroke(ink: PKInk(tool.inkType, color: tool.color), path: path)
    }

    func cancel() {
        wet.removeFromSuperlayer()
        points = []
    }
}
