//
//  FileSplit.swift
//  SubjectsFeature
//

import SwiftUI
import Theme

/// What the second of two files can do with its place.
struct FilePlace {
    let side: FileSide
    let onChoose: (FileSide) -> Void
    /// A finger holds it by its upper edge.
    let onHand: (WindowHand) -> Void
}

/// Two things with a line between them that can be moved, such as two files.
/// The second one lies at any side. Without it, the first has all the room.
struct FileSplit<First: View, Second: View>: View {
    let size: CGSize
    let hasSecond: Bool
    /// Read aloud, such as "Room for the Two Files".
    let name: String
    let handleID: String
    @Binding var share: Double
    let side: FileSide
    var onSide: (FileSide) -> Void = { _ in }
    @ViewBuilder let first: First
    @ViewBuilder let second: (FilePlace) -> Second

    /// While a finger holds the second one. `side` is `nil` where it would stay.
    private struct Carried: Equatable { var side: FileSide? }

    @State private var carried: Carried?
    @State private var origin = CGPoint.zero
    @Environment(\.palette) private var palette

    var body: some View {
        let room = side.room(of: share, in: size), area = side.rect(of: share, in: size)
        // Both stay the same views at every side, so nothing is opened again.
        ZStack(alignment: .topLeading) {
            first
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(hasSecond ? room : EdgeInsets())
            if hasSecond {
                second(FilePlace(side: side, onChoose: onSide, onHand: carry))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(carried == nil ? 1 : 0.6)
                    .padding(EdgeInsets(top: area.minY, leading: area.minX, bottom: size.height - area.maxY, trailing: size.width - area.maxX))
                line(at: side.line(of: area))
                handle(at: side.line(of: area))
                landing
            }
        }
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin = $0 }
    }

    /// Only this moves softly. The pages would be drawn anew for every width on
    /// the way.
    private var landing: some View {
        ZStack(alignment: .topLeading) {
            if let new = carried?.side { LandingArea(rect: new.rect(of: share, in: size)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .animation(AmgiMotion.standard, value: carried)
    }

    private func line(at place: CGFloat) -> some View {
        Rectangle()
            .fill(palette.border)
            .frame(width: side.isAcross ? 1 : size.width, height: side.isAcross ? size.height : 1)
            .offset(x: side.isAcross ? place - 0.5 : 0, y: side.isAcross ? 0 : place - 0.5)
            .allowsHitTesting(false)
    }

    private func handle(at place: CGFloat) -> some View {
        SplitHandle(
            size: size, isWide: side.isAcross, place: place, share: FileShare.near(share), name: name, id: handleID,
            settled: { side.line(of: side.rect(of: side.share(at: $0, in: size), in: size)) },
            onMove: { share = side.share(at: $0, in: size) }
        )
    }

    /// Only the place changes: how large the two are has its own handle.
    private func carry(_ hand: WindowHand) {
        guard case .move(let way, let finger, let isDone) = hand else { return }
        // A finger that only slipped moves nothing.
        guard carried != nil || hypot(way.width, way.height) > 44 else { return }
        let new = FileSide.near(CGPoint(x: finger.x - origin.x, y: finger.y - origin.y), in: size, from: side)
        carried = isDone ? nil : Carried(side: new)
        if isDone, let new { onSide(new) }
    }
}
