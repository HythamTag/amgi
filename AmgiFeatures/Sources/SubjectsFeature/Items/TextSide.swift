//
//  TextSide.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// To which side typed words go.
enum TextSide: String, Codable, CaseIterable, Sendable {
    case left, centre, right

    /// How much of the free room lies in front of a line.
    var share: CGFloat {
        switch self {
        case .left: 0
        case .centre: 0.5
        case .right: 1
        }
    }

    var alignment: NSTextAlignment {
        switch self {
        case .left: .left
        case .centre: .center
        case .right: .right
        }
    }

    var label: String {
        switch self {
        case .left: L("Left")
        case .centre: L("Centre")
        case .right: L("Right")
        }
    }

    var symbol: String {
        switch self {
        case .left: "text.alignleft"
        case .centre: "text.aligncenter"
        case .right: "text.alignright"
        }
    }

    /// The three of them beside each other.
    @MainActor
    static func menu(_ now: TextSide?, onChoose: @escaping (TextSide) -> Void) -> UIMenu {
        UIMenu(title: L("Alignment"), options: .displayInline, preferredElementSize: .medium, children: allCases.map { side in
            UIAction(title: side.label, image: UIImage(systemName: side.symbol), state: side == now ? .on : .off) { _ in onChoose(side) }
        })
    }
}
