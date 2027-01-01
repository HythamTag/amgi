//
//  AskWindow.swift
//  SubjectsFeature
//

import Foundation
import SwiftUI
import Theme
import UI

/// The questions and answers about a loop, in a small window beside it. The
/// page stays in sight, and the pens go on writing on it.
struct AskWindow: View {
    static let dockKey = "ask.dock"
    static let shareKey = "ask.share"

    let model: AskModel
    let document: DocumentModel
    /// Between the bar at the top and the pens.
    let room: CGSize
    /// Around the loop, in the same room.
    let loop: CGRect
    let origin: CGPoint

    private struct Carried {
        var rect: CGRect
        var finger: CGPoint
    }

    private struct Calm: Equatable {
        var dock: VideoDock
        var place: WindowPlace
        var isCarried: Bool
        var isSmall: Bool
        var room: CGSize
        var share: Double
    }

    @State private var place: WindowPlace?
    @State private var carried: Carried?
    @State private var stretched: CGFloat = 1
    @State private var small: CGFloat = 220
    @State private var whole = CGSize.zero
    @GestureState private var pulled: CGSize?
    @AppStorage("ask.size") private var factor = 1.0
    @AppStorage(Self.dockKey) private var dock = VideoDock.window
    @AppStorage(Self.shareKey) private var share = VideoLook.half
    @Environment(\.palette) private var palette

    private static let size = CGSize(width: 400, height: 500)
    private static let minimum = CGSize(width: 320, height: 320)
    private static let placeKey = "ask.place"

    private var isSmall: Bool { model.turns.isEmpty }
    private var isDocked: Bool { dock != .window && carried == nil }
    private var dockShare: Double { AskPlace.dockShare(share, on: dock, in: room) }
    private var basePlace: WindowPlace { place ?? savedPlace ?? initialPlace }
    private var calm: Calm {
        Calm(dock: dock, place: basePlace, isCarried: carried != nil, isSmall: isSmall, room: room, share: share)
    }
    private var knobSide: Alignment {
        let corner = basePlace.corner
        return Alignment(horizontal: corner.isLeft ? .leading : .trailing, vertical: corner.isTop ? .top : .bottom)
    }
    private var target: VideoDock? { carried.flatMap { WindowPlace.dock(of: $0.rect, finger: $0.finger, in: room) } }

    private var savedPlace: WindowPlace? {
        guard
            let saved = UserDefaults.standard.dictionary(forKey: Self.placeKey),
            saved["id"] as? String == String(describing: model.id),
            let numbers = saved["place"] as? [Double],
            numbers.count == 4
        else { return nil }
        return WindowPlace(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }

    private var initialPlace: WindowPlace {
        let room = whole == .zero ? self.room : whole
        let factor = CGFloat(min(max(factor, 0.8), 2))
        let size = CGSize(width: Self.size.width * factor, height: Self.size.height * factor)
        let found = AskPlace(for: size, beside: loop, in: room)
        return WindowPlace(x: 0, y: 0, width: found.rect.width, height: found.rect.height).at(found.rect.origin, in: room)
    }

    private var settledPlace: WindowPlace {
        var place = basePlace
        if isSmall, small < place.height { place.height = small }
        return place
    }

    private var floatingPlace: WindowPlace {
        var place = settledPlace
        if let pulled { place = place.resized(by: pulled, at: place.corner, in: room, minimum: Self.minimum) }
        if stretched != 1 { place = place.scaled(by: stretched, in: room, minimum: Self.minimum) }
        return place
    }

    private var rect: CGRect {
        if let carried {
            var rect = carried.rect
            rect.origin.y = min(max(rect.minY, WindowPlace.margin), max(room.height - 48, WindowPlace.margin))
            return rect
        }
        if isDocked { return dock.rect(of: dockShare, in: room, isBare: false) }
        return floatingPlace.rect(in: room)
    }

    var body: some View {
        let rect = rect
        let shape = RoundedRectangle(cornerRadius: isDocked ? 0 : AmgiRadius.control)
        ZStack(alignment: .topLeading) {
            if let target {
                LandingArea(rect: target.rect(of: AskPlace.dockShare(share, on: target, in: room), in: room, isBare: false))
            }
            panel(at: rect, shape: shape)
            if isDocked {
                handle(at: rect)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(AmgiMotion.standard, value: calm)
        .onChange(of: room, initial: true) {
            if room.width != whole.width || room.height > whole.height { whole = room }
        }
    }

    private func panel(at rect: CGRect, shape: RoundedRectangle) -> some View {
        AskPanel(model: model, document: document, onHand: hand, windowOptions: .init(dock: $dock, changeSize: changeSize)) {
            document.asked = nil
        }
            .frame(width: rect.width, height: isSmall && !isDocked ? nil : rect.height)
            .fixedSize(horizontal: false, vertical: isSmall && !isDocked)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if isSmall && !isDocked { small = $0 } }
            .clipShape(shape)
            .overlay { shape.strokeBorder(palette.border, lineWidth: isDocked ? 0.5 : 1).allowsHitTesting(false) }
            .background { shape.fill(palette.surface).amgiChromeShadow(shape, radius: 18, y: 6, opacity: isDocked ? 0 : 0.22) }
            .overlay(alignment: knobSide) { if !isDocked, carried == nil { resizeHandle } }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("ask.panel")
            .offset(x: rect.minX, y: rect.minY)
    }

    private var resizeHandle: some View {
        let corner = settledPlace.corner
        return Image(systemName: "arrow.up.left.and.arrow.down.right")
            .rotationEffect(.degrees(corner.isLeft == corner.isTop ? 0 : 90))
            .amgiFont(.captionBold)
            .foregroundStyle(palette.accent)
            .frame(width: 28, height: 28)
            .background(palette.surface, in: .circle)
            .overlay { Circle().strokeBorder(palette.border, lineWidth: 1) }
            .frame(width: 48, height: 48)
            .contentShape(.circle)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($pulled) { value, pulled, _ in pulled = value.translation }
                    .onEnded { value in
                        commit(settledPlace.resized(by: value.translation, at: corner, in: room, minimum: Self.minimum))
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(L("Size of the Ask Panel"))
            .accessibilityValue(Text(verbatim: "\(Int(basePlace.width))"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: changeSize(by: 1.15)
                case .decrement: changeSize(by: 1 / 1.15)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("ask.size")
            .offset(x: corner.isLeft ? -24 : 24, y: corner.isTop ? -24 : 24)
    }

    private func handle(at rect: CGRect) -> some View {
        SplitHandle(
            size: room, isWide: dock.isAcross, place: dock.line(of: rect), share: 1 - dockShare,
            name: L("Room for the Ask Panel"), id: "ask.handle",
            increasesTowardStart: dock == .right || dock == .bottom,
            settled: { line in
                let share = AskPlace.dockShare(dock.share(at: line, in: room), on: dock, in: room)
                return dock.line(of: dock.rect(of: share, in: room, isBare: false))
            },
            onMove: { share = AskPlace.dockShare(dock.share(at: $0, in: room), on: dock, in: room) }
        )
        .frame(width: room.width, height: room.height)
    }

    private func hand(_ hand: WindowHand) {
        switch hand {
        case .move(let way, let finger, isDone: false):
            carried = pushed(by: way, finger)
        case .move(let way, let finger, isDone: true):
            let end = pushed(by: way, finger)
            carried = nil
            guard let end else { return }
            let edge = WindowPlace.dock(of: end.rect, finger: local(finger), in: room)
            if edge == nil {
                commit(basePlace.at(end.rect.origin, in: room))
            }
            dock = edge ?? .window
        case .scale(let factor, isDone: false):
            if dock == .window { stretched = factor }
        case .scale(let factor, isDone: true):
            stretched = 1
            changeSize(by: factor)
        }
    }

    private func pushed(by way: CGSize, _ finger: CGPoint) -> Carried? {
        if dock == .window {
            return Carried(rect: floatingPlace.rect(in: room).offsetBy(dx: way.width, dy: way.height), finger: local(finger))
        }
        guard carried != nil || hypot(way.width, way.height) > 24 else { return nil }
        let size = settledPlace.rect(in: room).size
        let finger = local(finger)
        return Carried(
            rect: CGRect(x: finger.x - size.width / 2, y: finger.y - 24, width: size.width, height: size.height),
            finger: finger
        )
    }

    private func local(_ finger: CGPoint) -> CGPoint {
        CGPoint(x: finger.x - origin.x, y: finger.y - origin.y)
    }

    private func changeSize(by factor: CGFloat) {
        if isDocked {
            let wanted = 1 - (1 - dockShare) * Double(factor)
            share = AskPlace.dockShare(wanted, on: dock, in: room)
        } else {
            commit(settledPlace.scaled(by: factor, in: room, minimum: Self.minimum))
        }
    }

    private func commit(_ place: WindowPlace) {
        let place = place.settled(in: room)
        self.place = place
        self.factor = min(max(Double(place.width / Self.size.width), 0.8), 2)
        let saved: [String: Any] = [
            "id": String(describing: model.id),
            "place": [place.x, place.y, place.width, place.height].map(Double.init),
        ]
        UserDefaults.standard.set(saved, forKey: Self.placeKey)
    }
}
