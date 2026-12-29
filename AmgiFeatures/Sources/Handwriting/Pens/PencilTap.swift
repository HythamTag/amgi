//
//  PencilTap.swift
//  Handwriting
//

import Foundation

/// What two taps on the side of the pencil do.
package enum PencilTap: String, CaseIterable, Identifiable, Sendable {
    case undo
    /// The eraser, and back to the pen with the next two taps.
    case eraser

    package static let key = "pens.doubleTap"
    package static let standard = PencilTap.undo
    package var id: String { rawValue }
}
