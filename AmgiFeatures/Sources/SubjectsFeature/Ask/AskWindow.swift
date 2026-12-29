//
//  AskWindow.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// The questions and answers about a loop, in a small window beside it. The
/// page stays in sight, and the pens go on writing on it.
struct AskWindow: View {
    let model: AskModel
    let document: DocumentModel
    /// Between the bar at the top and the pens.
    let room: CGSize
    /// Around the loop, in the same room.
    let loop: CGRect

    /// Where a finger has put it.
    @State private var moved = CGSize.zero
    @State private var pulled = CGSize.zero
    @State private var stretched: CGFloat = 1
    /// Its height before there is an answer.
    @State private var small: CGFloat = 220
    /// The room without a keyboard.
    @State private var whole = CGSize.zero
    @AppStorage("ask.size") private var factor = 1.0
    @Environment(\.palette) private var palette

    private static let shape = RoundedRectangle(cornerRadius: AmgiRadius.control)
    private static let size = CGSize(width: 400, height: 500)

    /// Nothing to read yet, so it is only as high as it has to be.
    private var isSmall: Bool { model.turns.isEmpty }

    var body: some View {
        let rect = rect
        AskPanel(model: model, document: document, onHand: hand) { document.asked = nil }
            .frame(width: rect.width, height: isSmall ? nil : rect.height)
            .fixedSize(horizontal: false, vertical: isSmall)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if isSmall { small = $0 } }
            .clipShape(Self.shape)
            .overlay { Self.shape.strokeBorder(palette.border, lineWidth: 1) }
            .background { Self.shape.fill(palette.surface).amgiChromeShadow(Self.shape, radius: 18, y: 6, opacity: 0.22) }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("ask.panel")
            .offset(x: rect.minX, y: rect.minY)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(AmgiMotion.standard, value: isSmall)
            .animation(AmgiMotion.standard, value: room)
            .onChange(of: room, initial: true) {
                if room.width != whole.width || room.height > whole.height { whole = room }
            }
    }

    // MARK: Where it is

    /// Without what a finger did.
    private var beginning: CGRect {
        let factor = min(max(factor * stretched, 0.8), 2)
        let place = AskPlace(
            for: CGSize(width: Self.size.width * factor, height: Self.size.height * factor), beside: loop, in: whole == .zero ? room : whole
        )
        guard isSmall, small < place.rect.height else { return place.rect }
        var rect = place.rect
        if place.isAbove { rect.origin.y = rect.maxY - small }
        rect.size.height = small
        return rect
    }

    private var rect: CGRect {
        AskPlace.kept(beginning.offsetBy(dx: moved.width + pulled.width, dy: moved.height + pulled.height), in: room)
    }

    private func hand(_ hand: WindowHand) {
        switch hand {
        case .move(let way, _, isDone: false): pulled = way
        case .scale(let factor, isDone: false): stretched = factor
        case .move(_, _, isDone: true):
            // Behind the edge there is nothing to come back from.
            let now = rect, old = beginning
            pulled = .zero
            moved = CGSize(width: now.minX - old.minX, height: now.minY - old.minY)
        case .scale(let factor, isDone: true):
            stretched = 1
            self.factor = min(max(self.factor * factor, 0.8), 2)
        }
    }
}
