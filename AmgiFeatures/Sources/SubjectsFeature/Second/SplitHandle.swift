//
//  SplitHandle.swift
//  SubjectsFeature
//

import SwiftUI
import Theme

/// The grip on the line between two things. The pages stay as they are until it
/// is let go: they are drawn anew for every width.
struct SplitHandle: View {
    let size: CGSize
    /// The two lie beside each other, and not one above the other.
    let isWide: Bool
    /// Where the line is, from the left or from the top.
    let place: CGFloat
    /// Of the first one, read aloud.
    let share: Double
    /// Read aloud, such as "Room for the Two Files".
    let name: String
    let id: String
    var increasesTowardStart = false
    /// Where the line stops when it is pulled to a place.
    let settled: (CGFloat) -> CGFloat
    let onMove: (CGFloat) -> Void

    @GestureState private var moved: CGFloat = 0
    @Environment(\.palette) private var palette

    private var length: CGFloat { isWide ? size.width : size.height }

    var body: some View {
        let place = moved == 0 ? place : settled(place + moved)
        ZStack {
            if moved != 0 {
                Rectangle().fill(palette.accent).frame(width: isWide ? 2 : size.width, height: isWide ? size.height : 2)
            }
            Capsule()
                .fill(moved == 0 ? palette.textTertiary : palette.accent)
                .frame(width: isWide ? 5 : 44, height: isWide ? 44 : 5)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .updating($moved) { value, moved, _ in moved = way(value) }
                        .onEnded { onMove(self.place + way($0)) }
                )
        }
        .position(x: isWide ? place : size.width / 2, y: isWide ? size.height / 2 : place)
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue(Text(share, format: .percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            let positive = (direction == .increment) != increasesTowardStart
            onMove(self.place + length * (positive ? 0.1 : -0.1))
        }
        .accessibilityIdentifier(id)
    }

    private func way(_ value: DragGesture.Value) -> CGFloat { isWide ? value.translation.width : value.translation.height }
}
