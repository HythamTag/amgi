//
//  AskWindow.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

private enum AskDock: String, CaseIterable, Identifiable {
    case window, left, right, top, bottom

    var id: Self { self }
    var title: String {
        switch self {
        case .window: L("Small Window")
        case .left: L("Dock Left")
        case .right: L("Dock Right")
        case .top: L("Dock Above")
        case .bottom: L("Dock Below")
        }
    }
    var symbol: String {
        switch self {
        case .window: "pip"
        case .left: "rectangle.leadinghalf.inset.filled"
        case .right: "rectangle.trailinghalf.inset.filled"
        case .top: "rectangle.topthird.inset.filled"
        case .bottom: "rectangle.bottomthird.inset.filled"
        }
    }
}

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
    @AppStorage("ask.dock") private var dockName = AskDock.window.rawValue
    @Environment(\.palette) private var palette

    private static let shape = RoundedRectangle(cornerRadius: AmgiRadius.control)
    private static let size = CGSize(width: 400, height: 500)
    private var dock: AskDock { AskDock(rawValue: dockName) ?? .window }
    private var dockBinding: Binding<AskDock> {
        Binding(get: { dock }, set: { dockName = $0.rawValue })
    }

    /// Nothing to read yet, so it is only as high as it has to be.
    private var isSmall: Bool { model.turns.isEmpty }

    var body: some View {
        let rect = rect
        AskPanel(model: model, document: document, onHand: hand) { document.asked = nil }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 0) {
                    Menu {
                        Picker(L("Place"), selection: dockBinding) {
                            ForEach(AskDock.allCases) { place in
                                Label(place.title, systemImage: place.symbol).tag(place)
                            }
                        }
                        Button(L("Smaller"), systemImage: "minus.magnifyingglass") { factor = min(max(factor / 1.15, 0.8), 2) }
                        Button(L("Larger"), systemImage: "plus.magnifyingglass") { factor = min(max(factor * 1.15, 0.8), 2) }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.accent)
                    .accessibilityLabel(L("Ask Panel Settings"))
                    resizeHandle
                }
                .padding(8)
            }
            .frame(width: rect.width, height: isSmall && small <= rect.height ? nil : rect.height)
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

    private var resizeHandle: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .amgiFont(.captionBold)
            .foregroundStyle(palette.accent)
            .frame(width: 44, height: 44)
            .background(palette.surface, in: .circle)
            .contentShape(.circle)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { hand(.scale(1 + $0.translation.width / Self.size.width, isDone: false)) }
                    .onEnded { hand(.scale(1 + $0.translation.width / Self.size.width, isDone: true)) }
            )
            .accessibilityElement()
            .accessibilityLabel(L("Size of the Ask Panel"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: hand(.scale(1.15, isDone: true))
                case .decrement: hand(.scale(1 / 1.15, isDone: true))
                @unknown default: break
                }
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
        let docked: CGRect
        switch dock {
        case .window:
            docked = beginning.offsetBy(dx: moved.width + pulled.width, dy: moved.height + pulled.height)
        case .left:
            docked = CGRect(x: 12, y: 12, width: min(beginning.width, max(room.width - 24, 0)), height: max(room.height - 24, 0))
        case .right:
            let width = min(beginning.width, max(room.width - 24, 0))
            docked = CGRect(x: room.width - width - 12, y: 12, width: width, height: max(room.height - 24, 0))
        case .top:
            docked = CGRect(x: 12, y: 12, width: max(room.width - 24, 0), height: min(beginning.height, room.height * 0.45))
        case .bottom:
            let height = min(beginning.height, room.height * 0.45)
            docked = CGRect(x: 12, y: room.height - height - 12, width: max(room.width - 24, 0), height: height)
        }
        return AskPlace.kept(docked, in: room)
    }

    private func hand(_ hand: WindowHand) {
        switch hand {
        case .move(let way, _, isDone: false): if dock == .window { pulled = way }
        case .scale(let factor, isDone: false): stretched = factor
        case .move(_, _, isDone: true):
            guard dock == .window else { return }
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
