//
//  FloatingWindow.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// The content supplies the header and its actions. The window owns movement,
/// resizing, the dock preview and the divider, regardless of what is inside.
struct WindowFrame {
    let rect: CGRect
    let isDocked: Bool
    let onHand: ((WindowHand) -> Void)?
    let controls: WindowControls
}

/// Touch and VoiceOver alternatives to resizing and rearranging panels.
struct WindowControls: View {
    @Binding var dock: VideoDock
    @Binding var expanded: Bool
    let scale: (CGFloat) -> Void
    let adjust: (SizePoint, CGFloat) -> Void

    var body: some View {
        Button(expanded ? L("Restore Window") : L("Expand Window"), systemImage: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
            expanded.toggle()
        }
        if !expanded {
            Picker(L("Place"), selection: $dock) {
                ForEach(VideoDock.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.menu)
            Button(L("Smaller"), systemImage: "minus.magnifyingglass") { scale(1 / 1.15) }
            Button(L("Larger"), systemImage: "plus.magnifyingglass") { scale(1.15) }
            if dock == .window {
                Menu(L("Window Size")) {
                    Button(L("Wider")) { adjust(.right, 44) }
                    Button(L("Narrower")) { adjust(.right, -44) }
                    Button(L("Taller")) { adjust(.bottom, 44) }
                    Button(L("Shorter")) { adjust(.bottom, -44) }
                }
            }
        }
    }
}

struct FloatingWindow<Content: View>: View {
    let id: String
    let sizeLabel: String
    let dividerLabel: String
    let room: CGSize
    let origin: CGPoint
    let place: WindowPlace
    let minimum: CGSize
    @Binding var dock: VideoDock
    @Binding var share: Double
    let isWriting: () -> Bool
    let save: (WindowPlace, Bool) -> Void
    var fullSize: CGSize?
    var fixed: VideoDock?
    var stacked = false
    var hiddenX: CGFloat?
    var dockRect: ((VideoDock, Double) -> CGRect)?
    var limit: (Double, VideoDock) -> Double = { share, _ in FileShare.near(share) }
    @ViewBuilder let content: (WindowFrame) -> Content

    private struct Carried {
        var rect: CGRect
        var finger: CGPoint
    }

    private struct Pull {
        let point: SizePoint
        let translation: CGSize
    }

    @State private var expanded = false
    @State private var carried: Carried?
    @State private var pinching: WindowPlace?
    @State private var pinchStart: WindowPlace?
    @State private var dividerPreview: Double?
    @GestureState private var pull: Pull?
    @Environment(\.palette) private var palette

    private var whole: CGSize { fullSize ?? room }
    private var edge: VideoDock { stacked ? .bottom : fixed ?? dock }
    private var isDocked: Bool { edge != .window && carried == nil }
    private var dockShare: Double { limit(share, edge) }

    private func docked(_ side: VideoDock, _ share: Double) -> CGRect {
        dockRect?(side, share) ?? side.rect(of: share, in: whole, isBare: false)
    }

    private var fillsRoom: Bool { expanded && fixed == nil }
    private var frame: CGRect {
        if fillsRoom { return CGRect(origin: .zero, size: room) }
        if let carried {
            var rect = carried.rect
            rect.origin.y = min(max(rect.minY, WindowPlace.margin), max(room.height - 48, WindowPlace.margin))
            return rect
        }
        if isDocked { return docked(edge, dividerPreview ?? dockShare) }
        if let pull { return resized(pull).rect(in: room) }
        return (pinching ?? place).rect(in: room)
    }

    var body: some View {
        let rect = frame
        ZStack(alignment: .topLeading) {
            if !stacked, let carried, let target = WindowPlace.dock(of: carried.rect, finger: carried.finger, in: room) {
                LandingArea(rect: docked(target, limit(share, target)))
            }
            panel(rect)
            if hiddenX == nil, carried == nil, !fillsRoom {
                if isDocked {
                    divider(rect)
                } else {
                    let corner = place.corner
                    grip(corner.x < 0 ? .left : .right, at: rect)
                    grip(.bottom, at: rect)
                    grip(corner, at: rect)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(AmgiMotion.standard, value: edge)
        .animation(AmgiMotion.standard, value: hiddenX)
        .onChange(of: expanded) { cancelPinch() }
        .onChange(of: room) { cancelPinch() }
        .onChange(of: edge) { cancelPinch() }
    }

    private func panel(_ rect: CGRect) -> some View {
        let shape = RoundedRectangle(cornerRadius: isDocked ? 0 : AmgiRadius.control)
        let controls = WindowControls(dock: $dock, expanded: $expanded, scale: scale, adjust: adjust)
        let drag: ((WindowHand) -> Void)? = fillsRoom || fixed != nil ? nil : { move($0) }
        let window = WindowFrame(rect: rect, isDocked: isDocked, onHand: drag, controls: controls)
        return content(window)
            .padding(.bottom, isDocked || fillsRoom ? 0 : WindowPlace.gripInset)
            .frame(width: rect.width, height: rect.height, alignment: .top)
            .background(palette.surface)
            .clipShape(shape)
            .contentShape(shape)
            .overlay { shape.strokeBorder(palette.border, lineWidth: isDocked ? 0.5 : 1).allowsHitTesting(false) }
            .amgiChromeShadow(shape, radius: 18, y: 6, opacity: isDocked ? 0 : 0.22)
            .gesture(WindowPinch(canStart: { !fillsRoom && fixed == nil && hiddenX == nil && !isWriting() }, onChange: pinch))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("\(id).panel")
            .accessibilityHidden(hiddenX != nil)
            .offset(x: hiddenX ?? rect.minX, y: rect.minY)
    }

    private func divider(_ rect: CGRect) -> some View {
        SplitHandle(
            size: whole, isWide: edge.isAcross, place: edge.line(of: rect), share: 1 - dockShare,
            name: dividerLabel, id: "\(id).handle", increasesTowardStart: edge == .right || edge == .bottom,
            settled: { line in
                let value = limit(edge.share(at: line, in: whole), edge)
                return edge.line(of: docked(edge, value))
            },
            onMove: { if !isWriting() { share = limit(edge.share(at: $0, in: whole), edge) } }
        )
        .frame(width: whole.width, height: whole.height)
    }

    // MARK: One finger

    private func move(_ hand: WindowHand) {
        guard !fillsRoom, fixed == nil, pinching == nil, dividerPreview == nil, pull == nil, !isWriting() else {
            carried = nil
            return
        }
        let finger = CGPoint(x: hand.finger.x - origin.x, y: hand.finger.y - origin.y)
        var rect = place.rect(in: room)
        if edge == .window {
            rect = rect.offsetBy(dx: hand.way.width, dy: hand.way.height)
        } else {
            guard carried != nil || hypot(hand.way.width, hand.way.height) > 24 else { return }
            rect.origin = CGPoint(x: finger.x - rect.width / 2, y: finger.y - 24)
        }
        guard hand.isDone else {
            carried = Carried(rect: rect, finger: finger)
            return
        }
        carried = nil
        // Drag out of a shared column to restore the previous floating frame.
        if stacked {
            dock = .window
            return
        }
        let target = WindowPlace.dock(of: rect, finger: finger, in: room)
        if target == nil { save(place.at(rect.origin, in: room).settled(in: room), false) }
        dock = target ?? .window
    }

    private func resized(_ pull: Pull) -> WindowPlace {
        place.resized(by: pull.translation, from: pull.point, in: room, minimum: minimum)
    }

    private func grip(_ point: SizePoint, at rect: CGRect) -> some View {
        let corner = point.isCorner, horizontal = point.x == 0
        let center = WindowPlace.gripCenter(point, on: rect, in: room)
        let active = pull?.point == point
        let name = corner ? sizeLabel : horizontal ? L("Window Height") : L("Window Width")
        let value = horizontal ? rect.height : rect.width
        let key = corner ? "size" : horizontal ? "height" : "width"
        return Group {
            if corner {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .rotationEffect(.degrees(point.x == point.y ? 0 : 90))
                    .amgiFont(.captionBold)
                    .foregroundStyle(active ? palette.onAccent : palette.accent)
                    .frame(width: 28, height: 28)
                    .background(active ? palette.accent : palette.surface, in: .circle)
                    .overlay { Circle().strokeBorder(palette.border, lineWidth: 1) }
            } else {
                Capsule()
                    .fill(active ? palette.accent : palette.textSecondary)
                    .frame(width: horizontal ? 36 : 5, height: horizontal ? 5 : 36)
                    .padding(2)
                    .background(palette.surface, in: .capsule)
            }
        }
        .frame(width: 44, height: 44)
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .updating($pull) { value, state, _ in
                    if !isWriting() { state = Pull(point: point, translation: value.translation) }
                }
                .onEnded { value in
                    if !isWriting() { save(resized(Pull(point: point, translation: value.translation)), true) }
                }
        )
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue(Text(verbatim: "\(Int(value))"))
        .accessibilityAdjustableAction { direction in
            let factor: CGFloat = direction == .increment ? 1.15 : 1 / 1.15
            if corner { return scale(factor) }
            let delta = CGSize(width: point.x * value * (factor - 1), height: point.y * value * (factor - 1))
            save(resized(Pull(point: point, translation: delta)), true)
        }
        .accessibilityIdentifier("\(id).\(key)")
        .position(center)
    }

    // MARK: Two fingers

    private func pinch(_ grip: Grip?, done: Bool) {
        guard let grip, grip.part == .both, !isWriting(), pull == nil else { return cancelPinch() }
        carried = nil
        if isDocked {
            let start = docked(edge, dockShare)
            let length = edge.isAcross ? whole.width : whole.height
            guard length > 0 else { return cancelPinch() }
            let span = edge.isAcross ? start.width : start.height
            let change = grip.dockGrowth(across: edge.isAcross, span: span)
            guard change != 0 else { return cancelPinch() }
            let new = limit(1 - Double((span + change) / length), edge)
            if done { share = new } else { dividerPreview = new }
        } else {
            let start = pinchStart ?? place
            let new = start.pinched(grip, in: room, minimum: minimum)
            if done { save(new, true) } else { pinchStart = start; pinching = new }
        }
        if done { cancelPinch() }
    }

    private func cancelPinch() {
        pinchStart = nil
        pinching = nil
        dividerPreview = nil
    }

    private func adjust(_ point: SizePoint, by amount: CGFloat) {
        guard !isWriting() else { return }
        let delta = CGSize(width: point.x * amount, height: point.y * amount)
        save(place.resized(by: delta, from: point, in: room, minimum: minimum), true)
    }

    private func scale(_ factor: CGFloat) {
        guard !isWriting() else { return }
        if isDocked {
            share = limit(1 - (1 - dockShare) * Double(factor), edge)
        } else {
            save(place.scaled(by: factor, in: room, minimum: minimum), true)
        }
    }
}
