//
//  PenBar.swift
//  Handwriting
//

import AppShared
package import SwiftUI
import Theme
import UI

/// The pens along the lower edge: undo, the pens, the one that asks for an
/// answer, eraser and lasso, what can be added, whether writing becomes type,
/// and how the pens write. The same bar on every paper of the app.
package struct PenBar<New: View, More: View>: View {
    private enum Options: Hashable { case pen(Pen.ID), eraser }

    private let tools: WritingTools
    private let asks: Binding<Bool>?
    private let types: Binding<Bool>?
    private let onUndo: () -> Void
    private let onRedo: () -> Void
    private let onHide: (() -> Void)?
    private let new: New
    private let more: More

    @State private var options: Options?
    /// For a moment, so that nobody wonders what two fingers did.
    @State private var glow: HistoryTap?
    @AppStorage(PencilTap.key) private var pencilTap = PencilTap.standard
    @Environment(\.palette) private var palette
    @Environment(\.preferredPencilSqueezeAction) private var squeeze

    private var box: PenBox { tools.box }
    private var isAsking: Bool { asks?.wrappedValue == true }

    /// - Parameters:
    ///   - asks: whether a loop for an answer is drawn now. `nil` where nobody
    ///     may ask.
    ///   - types: whether writing becomes type by itself when the pen rests.
    ///     `nil` where it never does.
    ///   - onUndo: where more than the ink can be undone.
    ///   - onHide: `nil` makes the bar small instead.
    package init(
        tools: WritingTools, asks: Binding<Bool>? = nil, types: Binding<Bool>? = nil, onUndo: (() -> Void)? = nil,
        onRedo: (() -> Void)? = nil, onHide: (() -> Void)? = nil, @ViewBuilder new: () -> New, @ViewBuilder more: () -> More
    ) {
        self.tools = tools
        self.asks = asks
        self.types = types
        self.onUndo = onUndo ?? tools.undo
        self.onRedo = onRedo ?? tools.redo
        self.onHide = onHide
        self.new = new()
        self.more = more()
    }

    package var body: some View {
        Group {
            if box.isSmall, onHide == nil {
                small
            } else {
                ViewThatFits(in: .horizontal) {
                    bar { pens }
                    bar { ScrollView(.horizontal) { pens }.scrollIndicators(.hidden).scrollClipDisabled() }
                }
            }
        }
        .padding(.horizontal, AmgiSpacing.sm)
        .closesPanel(options != nil) { options = nil }
        .animation(AmgiMotion.quick, value: box.held)
        .animation(AmgiMotion.quick, value: isAsking)
        .animation(AmgiMotion.quick, value: glow)
        .onChange(of: tools.lastTap) { light(tools.lastTap) }
        .animation(AmgiMotion.standard, value: box.isSmall)
        .sensoryFeedback(.selection, trigger: box.held)
        .onPencilDoubleTap { _ in answerDoubleTap() }
        .onPencilSqueeze { if case .ended = $0 { answer(squeeze) } }
    }

    // MARK: Large and small

    private func bar(@ViewBuilder _ pens: () -> some View) -> some View {
        HStack(spacing: 0) {
            history
            pens()
                .frame(height: PenBarSize.height, alignment: .top)
                // They stand in the bar and look out of it.
                .clipShape(OpenAbove())
                .padding(.horizontal, AmgiSpacing.sm)
            eraser
            tool(L("Lasso"), "lasso", isHeld: !isAsking && box.held == .lasso) { hold(.lasso) }
                .accessibilityIdentifier("pens.lasso")
            if New.self != EmptyView.self {
                Menu { new } label: { PenBarSymbol(symbol: "plus") }
                    .accessibilityLabel(L("Add"))
                    .accessibilityIdentifier("notebook.add")
            }
            if let types { typeButton(types) }
            menu
        }
        .padding(.horizontal, AmgiSpacing.sm)
        .frame(height: PenBarSize.height)
        .background { Capsule().fill(palette.surfaceElevated).amgiChromeShadow(Capsule(), radius: 14, y: 4, opacity: 0.16) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pens.bar")
    }

    private var small: some View {
        HStack(spacing: 0) {
            tool(L("Undo"), "arrow.uturn.backward", isHeld: glow?.isRedo == false, action: onUndo).opacity(tools.canUndo ? 1 : 0.35)
            Button { box.setSmall(false) } label: {
                Group {
                    switch box.held {
                    case .pen: PenPicture(look: .pen(box.pen.kind), colour: shown(box.pen)).offset(y: PenBarSize.held)
                    case .eraser: PenBarSymbol(symbol: "eraser")
                    case .lasso: PenBarSymbol(symbol: "lasso")
                    }
                }
                .frame(width: 52, height: PenBarSize.height, alignment: box.held == .eraser || box.held == .lasso ? .center : .top)
                .clipShape(OpenAbove())
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Show the Pens"))
            .accessibilityIdentifier("pens.show")
        }
        .padding(.horizontal, AmgiSpacing.sm)
        .frame(height: PenBarSize.height)
        .background { Capsule().fill(palette.surfaceElevated).amgiChromeShadow(Capsule(), radius: 14, y: 4, opacity: 0.16) }
    }

    // MARK: Parts

    /// Dim when there is nothing to undo, but never dead: a tap costs nothing.
    private var history: some View {
        HStack(spacing: 0) {
            tool(L("Undo"), "arrow.uturn.backward", isHeld: glow?.isRedo == false, action: onUndo)
                .opacity(tools.canUndo ? 1 : 0.35)
                .keyboardShortcut("z", modifiers: .command)
                .accessibilityIdentifier("pens.undo")
            tool(L("Redo"), "arrow.uturn.forward", isHeld: glow?.isRedo == true, action: onRedo)
                .opacity(tools.canRedo ? 1 : 0.35)
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .accessibilityIdentifier("pens.redo")
        }
    }

    private var pens: some View {
        HStack(spacing: 0) {
            ForEach(Array(box.pens.enumerated()), id: \.element.id) { index, pen in
                standing(.pen(pen.kind), colour: shown(pen), name: pen.name, isHeld: !isAsking && box.held == .pen(pen.id)) {
                    if !isAsking, box.held == .pen(pen.id) { options = .pen(pen.id) } else { hold(.pen(pen.id)) }
                }
                .accessibilityHint(box.held == .pen(pen.id) ? L("Colour and thickness") : "")
                .accessibilityIdentifier("pens.\(index)")
                .popover(isPresented: shows(.pen(pen.id)), arrowEdge: .bottom) { PenOptions(box: box, id: pen.id) { options = nil } }
            }
            if let asks {
                standing(.answer, name: L("AI Pen"), isHeld: isAsking) { asks.wrappedValue.toggle() }
                    .accessibilityHint(L("Circle what you want to ask about"))
                    .accessibilityIdentifier("subjects.loop")
            }
        }
    }

    private func standing(
        _ look: PenPicture.Look, colour: Color = .clear, name: String, isHeld: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            PenPicture(look: look, colour: colour)
                .offset(y: isHeld ? PenBarSize.held : PenBarSize.resting)
                .frame(width: PenBarSize.pen, height: PenBarSize.height, alignment: .top)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isHeld ? .isSelected : [])
    }

    private var eraser: some View {
        let isHeld = !isAsking && box.held == .eraser
        return tool(L("Eraser"), isHeld ? "eraser.fill" : "eraser", isHeld: isHeld) {
            if isHeld { options = .eraser } else { hold(.eraser) }
        }
        .accessibilityHint(isHeld ? L("What it takes away") : "")
        .accessibilityIdentifier("pens.eraser")
        .popover(isPresented: shows(.eraser), arrowEdge: .bottom) { EraserOptions(box: box) }
    }

    /// Blue: writing becomes type by itself. Without the colour it stays as it
    /// was written.
    private func typeButton(_ types: Binding<Bool>) -> some View {
        tool(L("Turn Into Type While I Write"), WritingSign.type, isHeld: types.wrappedValue) { types.wrappedValue.toggle() }
            .accessibilityValue(types.wrappedValue ? L("On") : L("Off"))
            .accessibilityIdentifier("pens.type")
            .sensoryFeedback(.selection, trigger: types.wrappedValue)
    }

    private var menu: some View {
        Menu {
            more
            Section {
                Toggle(isOn: Binding(get: { box.hasRuler }, set: { _ in box.toggleRuler() })) { Label(L("Ruler"), systemImage: "ruler") }
                    .accessibilityIdentifier("pens.ruler")
                Toggle(isOn: Binding(get: { tools.allowsFinger }, set: { tools.setAllowsFinger($0) })) {
                    Label(L("Draw with Finger"), systemImage: "hand.draw")
                }
                .accessibilityIdentifier("pens.finger")
            }
            Section {
                Button(L("Add a Pen…"), systemImage: "pencil.tip", action: addPen)
                    .disabled(!box.canAdd)
                    .accessibilityIdentifier("pens.add")
                Button(L("Hide the Pens"), systemImage: "chevron.down") {
                    if let onHide { onHide() } else { box.setSmall(true) }
                }
                .accessibilityIdentifier("pens.hide")
            }
        } label: {
            PenBarSymbol(symbol: "slider.horizontal.3")
        }
        .accessibilityLabel(L("Pen Settings"))
        .accessibilityIdentifier("pens.more")
    }

    private func tool(_ title: String, _ symbol: String, isHeld: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { PenBarSymbol(symbol: symbol, isHeld: isHeld) }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityAddTraits(isHeld ? .isSelected : [])
    }

    // MARK: Actions

    private func light(_ tap: HistoryTap?) {
        glow = tap
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if glow == tap { glow = nil }
        }
    }

    private func hold(_ new: PenBox.Held) {
        asks?.wrappedValue = false
        box.hold(new)
    }

    private func shows(_ one: Options) -> Binding<Bool> {
        Binding(get: { options == one }, set: { if !$0, options == one { options = nil } })
    }

    private func addPen() {
        asks?.wrappedValue = false
        let pen = box.add()
        Task {
            // The menu has to be gone first.
            try? await Task.sleep(for: .milliseconds(400))
            options = .pen(pen.id)
        }
    }

    private func shown(_ pen: Pen) -> Color { Color(uiColor: pen.shown(onDark: tools.isOnDarkPaper)) }

    /// Two taps on the side of the pencil.
    private func answerDoubleTap() {
        switch pencilTap {
        case .undo:
            guard tools.canUndo else { return }
            onUndo()
            light(HistoryTap(id: -tools.undoCount, isRedo: false))
        case .eraser: hold(box.held == .eraser ? .pen(box.pen.id) : .eraser)
        }
    }

    /// What someone chose for the pencil in the settings of the iPad.
    private func answer(_ action: PencilPreferredAction) {
        switch action {
        case .switchEraser: hold(box.held == .eraser ? .pen(box.pen.id) : .eraser)
        case .switchPrevious: box.switchBack()
        case .showColorPalette, .showInkAttributes: options = options == nil ? .pen(box.pen.id) : nil
        case .showContextualPalette: if onHide == nil { box.setSmall(!box.isSmall) }
        default: break
        }
    }
}

extension PenBar where New == EmptyView, More == EmptyView {
    package init(tools: WritingTools) { self.init(tools: tools, new: {}, more: {}) }
}

extension PenBar where New == EmptyView {
    package init(
        tools: WritingTools, asks: Binding<Bool>? = nil, types: Binding<Bool>? = nil, onUndo: (() -> Void)? = nil, onRedo: (() -> Void)? = nil,
        onHide: (() -> Void)? = nil, @ViewBuilder more: () -> More
    ) {
        self.init(tools: tools, asks: asks, types: types, onUndo: onUndo, onRedo: onRedo, onHide: onHide, new: {}, more: more)
    }
}

extension View {
    /// The pens below a sheet that has some paper on it.
    package func penBar(_ tools: WritingTools, isShown: Bool = true) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if isShown { PenBar(tools: tools).padding(.vertical, AmgiSpacing.sm) }
        }
    }
}

private enum PenBarSize {
    static let height: CGFloat = 58
    static let pen: CGFloat = 40
    /// How far down a pen stands, and the one in the hand.
    static let resting: CGFloat = 13
    static let held: CGFloat = -4
}

private struct PenBarSymbol: View {
    let symbol: String
    var isHeld = false

    @Environment(\.palette) private var palette

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: .regular))
            .foregroundStyle(isHeld ? palette.onAccent : palette.textPrimary)
            .frame(width: 38, height: 38)
            .background(isHeld ? palette.accentFill : .clear, in: .circle)
            .frame(width: 44, height: PenBarSize.height)
            .contentShape(.rect)
    }
}

/// Cuts off what is below or beside, but not what looks out above.
private struct OpenAbove: Shape {
    func path(in rect: CGRect) -> Path { Path(CGRect(x: rect.minX, y: rect.minY - 20, width: rect.width, height: rect.height + 20)) }
}
