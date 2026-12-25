//
//  MapBar.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// What can be done now: with the map, with one box or with several.
struct MapBar: View {
    private enum Panel: Hashable { case colour, shape, look }

    let model: DocumentModel
    @Bindable var map: MapModel
    /// `nil` where a round of cards can't start.
    let onStudy: ((Set<UUID>) -> Void)?
    let onPaper: () -> Void
    let onTomorrow: (([Int64]) -> Void)?

    @State private var panel: Panel?
    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            if map.test != nil {
                MapTestBar(map: map, onTomorrow: onTomorrow)
            } else if let question = map.question {
                MapDropBar(map: map, question: question)
            } else {
                ViewThatFits(in: .horizontal) {
                    buttons
                    ScrollView(.horizontal) { buttons }
                        .scrollIndicators(.hidden)
                        .clipShape(.capsule)
                }
                .amgiMaterial(.regular, in: .capsule)
            }
        }
        .padding(.horizontal, AmgiSpacing.md)
        .padding(.bottom, AmgiSpacing.md)
        .animation(AmgiMotion.quick, value: map.chosen.count)
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            if map.chosen.count > 1 || map.isChoosing { several } else if let box = map.one { single(box) } else { whole }
        }
        .padding(.horizontal, AmgiSpacing.md)
    }

    // MARK: The map

    @ViewBuilder
    private var whole: some View {
        MapBarButton(title: L("Undo"), symbol: "arrow.uturn.backward") { map.undo() }
        MapBarButton(title: L("Redo"), symbol: "arrow.uturn.forward") { map.redo() }
        Divider().frame(height: 32)
        MapBarButton(title: L("Draw"), symbol: "pencil.tip") { model.setMode(.write) }
            .accessibilityIdentifier("map.draw")
        MapBarButton(title: L("New Box"), symbol: "plus") { map.addChild() }
            .accessibilityIdentifier("map.new")
        MapBarButton(title: L("Select"), symbol: "lasso") { model.isLooping = true }
            .accessibilityIdentifier("map.select")
        if model.cards != nil, map.map.drafts().contains(where: { !$0.isList }) {
            MapBarButton(title: L("Make Cards"), symbol: "rectangle.stack.badge.plus") { map.cardsWish = .init() }
                .accessibilityIdentifier("map.cards.all")
        }
        shapeButton
        if !map.map.isTidy {
            MapBarButton(title: L("Tidy Up"), symbol: "wand.and.stars") { map.change { $0.tidyUp() } }
                .accessibilityIdentifier("map.tidy")
        }
        MapBarButton(title: L("What I See"), symbol: "eye") { panel = .look }
            .popover(isPresented: shows(.look)) {
                MapLookPanel(map: map) {
                    panel = nil
                    onPaper()
                }
            }
            .accessibilityIdentifier("map.look")
    }

    // MARK: One box

    @ViewBuilder
    private func single(_ box: MapBox) -> some View {
        let isMiddle = box.id == map.map.middle.id
        MapBarButton(title: L("Open"), symbol: "arrow.up.left.and.arrow.down.right") { map.open(box.id) }
            .accessibilityIdentifier("map.open")
        if box.inside != nil {
            MapBarButton(title: L("Go In"), symbol: NotebookKind.map.symbol) { map.enter(box.id) }
                .accessibilityIdentifier("map.enter")
        }
        MapBarButton(title: L("New Box"), symbol: "plus") { map.addChild(of: box.id) }
        MapBarButton(title: L("Connect"), symbol: "point.topleft.down.to.point.bottomright.curvepath") { map.connecting = box.id }
            .accessibilityIdentifier("map.connect")
        colourButton
        shapeButton
        Menu {
            Button(L("Rename"), systemImage: "pencil") { map.rename(box.id) }
            if map.pen.hasWriting(in: box.id) {
                Button(L("Turn the Writing in It Into Type"), systemImage: "textformat") { map.pen.turnIntoType(box.id) }
                    .accessibilityIdentifier("map.type")
            }
            if !map.map.children(of: box.id).isEmpty, !isMiddle {
                Button(box.isFolded ? L("Unfold") : L("Fold"), systemImage: box.isFolded ? "chevron.down" : "chevron.up") { map.toggleFold(box.id) }
                Button(L("Show Only This Branch"), systemImage: "scope") { map.setFocus(box.id) }
            }
            if !isMiddle, !box.parts.isEmpty || map.map.holdsMap(box) {
                Button(
                    map.map.isClosed(box) ? L("Show Its Content") : L("Show Only Its Name"),
                    systemImage: map.map.isClosed(box) ? "rectangle.expand.vertical" : "rectangle.compress.vertical"
                ) { map.toggleContent(box.id) }
            }
            Button(box.isFramed ? L("No Frame") : L("Frame Around It"), systemImage: "rectangle.dashed") { map.toggleFrame([box.id]) }
            if let onStudy, !map.cards(below: [box.id]).isEmpty {
                Button(L("Study Its Cards"), systemImage: "play") { onStudy([box.id]) }
            }
            if !isMiddle, model.cards != nil, !map.map.children(of: box.id).isEmpty {
                Button(L("Make Cards From This Branch…"), systemImage: "rectangle.stack.badge.plus") {
                    map.cardsWish = .init(boxes: Set(map.map.branch(of: box.id).map(\.id)))
                }
            }
            if let derivation = box.parts.lazy.compactMap(\.derivation).first {
                Button(L("Open the Derivation"), systemImage: "scroll") { map.openDerivation(derivation.id, on: model) }
            } else {
                Button(L("Add a Derivation"), systemImage: "scroll") { map.addDerivation(to: box.id, on: model) }
            }
            if !isMiddle, box.inside == nil, model.maps != nil {
                Button(L("Put a Map Inside…"), systemImage: NotebookKind.map.symbol) { map.fills = box.id }
            }
            if !isMiddle {
                Section {
                    Button(L("Take Off the Map"), systemImage: "trash", role: .destructive) { map.takeOff([box.id]) }
                }
            }
        } label: {
            MapBarLabel(title: L("More"), symbol: "ellipsis")
        }
        .accessibilityIdentifier("map.more")
    }

    // MARK: Several boxes

    @ViewBuilder
    private var several: some View {
        Text("\(map.chosen.count) boxes", bundle: .module)
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, AmgiSpacing.md)
            .fixedSize()
        Group {
            if let onStudy, !map.cards(below: map.chosen).isEmpty {
                MapBarButton(title: L("Study"), symbol: "play") { onStudy(map.chosen) }
            }
            if model.cards != nil {
                MapBarButton(title: L("Make Cards"), symbol: "rectangle.stack.badge.plus") { map.cardsWish = .init(boxes: map.chosen) }
                    .accessibilityIdentifier("map.cards.chosen")
            }
            if map.chosen.count > 1 {
                MapBarButton(title: L("Join"), symbol: "square.on.square") { map.joinChosen() }
            }
            colourButton
            MapBarButton(title: L("Frame"), symbol: "rectangle.dashed") { map.toggleFrame(map.chosen) }
            MapBarButton(title: L("Take Off"), symbol: "trash", isDestructive: true) { map.takeOff(map.chosen) }
        }
        .disabled(map.chosen.isEmpty)
        MapBarButton(title: L("Done"), symbol: "checkmark") { map.stopChoosing() }
            .accessibilityIdentifier("map.done")
    }

    // MARK: Panels

    private func shows(_ wanted: Panel) -> Binding<Bool> {
        Binding(get: { panel == wanted }, set: { if !$0, panel == wanted { panel = nil } })
    }

    private var colourButton: some View {
        MapBarButton(title: L("Colour"), symbol: "paintpalette") { panel = .colour }
            .popover(isPresented: shows(.colour)) { MapColourPanel(map: map) }
            .accessibilityIdentifier("map.colour")
    }

    private var shapeButton: some View {
        MapBarButton(title: L("Shape"), symbol: "list.bullet.indent") { panel = .shape }
            .popover(isPresented: shows(.shape)) { MapShapePanel(map: map) }
            .accessibilityIdentifier("map.shape")
    }
}

struct MapBarLabel: View {
    let title: String
    let symbol: String
    var isDestructive = false

    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(spacing: AmgiSpacing.xxs) {
            Image(systemName: symbol)
                .amgiFont(.body)
                .frame(height: 22)
            Text(title)
                .amgiFont(.micro)
                .fixedSize()
        }
        .foregroundStyle(isDestructive ? palette.danger : palette.textPrimary)
        .opacity(isEnabled ? 1 : 0.4)
        .padding(.horizontal, AmgiSpacing.sm)
        .frame(minWidth: 58, minHeight: 56)
        .contentShape(.rect)
    }
}

struct MapBarButton: View {
    let title: String
    let symbol: String
    var isDestructive = false
    let action: () -> Void

    var body: some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            MapBarLabel(title: title, symbol: symbol, isDestructive: isDestructive)
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(title)
    }
}

/// A box was dropped on another one. It waits where it was until this has an
/// answer.
private struct MapDropBar: View {
    let map: MapModel
    let question: MapModel.Question

    @Environment(\.palette) private var palette

    private var names: String {
        let moved = question.boxes.count == 1 ? name(question.boxes.first) : L("\(question.boxes.count) boxes")
        return L("\(moved) on \(name(question.target))")
    }

    private func name(_ id: UUID?) -> String {
        let title = map.map[id]?.title ?? ""
        return title.isEmpty ? L("No Name") : title
    }

    var body: some View {
        VStack(spacing: AmgiSpacing.sm) {
            Text(names)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            HStack(spacing: AmgiSpacing.sm) {
                ForEach(MapDropAnswer.allCases) { answer in
                    if map.canAnswer(question, answer) {
                        Button { map.answer(question, answer) } label: { label(answer) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("map.drop.\(answer)")
                    }
                }
            }
            Button(L("Cancel")) { map.question = nil }
                .frame(minHeight: 44)
        }
        .padding(AmgiSpacing.lg)
        .amgiMaterial(.regular, in: .rect(cornerRadius: AmgiRadius.card))
    }

    private func label(_ answer: MapDropAnswer) -> some View {
        let (title, detail, symbol) = switch answer {
        case .under: (L("Under It"), L("as a branch"), "list.bullet.indent")
        case .into: (L("Into It"), L("two become one"), "square.on.square")
        case .line: (L("Only a Line"), L("both stay"), "point.topleft.down.to.point.bottomright.curvepath")
        }
        return VStack(spacing: AmgiSpacing.xxs) {
            Image(systemName: symbol).foregroundStyle(palette.accent).frame(height: 24)
            Text(title).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
            Text(detail).amgiFont(.caption).foregroundStyle(palette.textSecondary)
        }
        .frame(minWidth: 104, minHeight: 80)
        .padding(.horizontal, AmgiSpacing.xs)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.control))
        .accessibilityElement(children: .combine)
    }
}
