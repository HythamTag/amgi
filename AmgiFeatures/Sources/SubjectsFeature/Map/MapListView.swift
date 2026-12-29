//
//  MapListView.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// A map as lines that someone can write quickly: Return makes the next one,
/// and Tab puts it below the one above.
struct MapListView: View {
    let map: MapModel
    let filter: MapFilter

    @FocusState private var typing: UUID?
    @Environment(\.palette) private var palette

    private var rows: [(box: MapBox, level: Int)] {
        filter == .all ? map.map.rows() : map.map.rows(all: true).filter { filter.fits($0.box, map.known[$0.box.id]?.known) }
    }

    var body: some View {
        let rows = rows
        ScrollViewReader { proxy in
            List {
                ForEach(rows, id: \.box.id) { row in
                    MapListRow(map: map, box: row.box, level: row.level, isWhole: filter == .all, typing: $typing)
                        .moveDisabled(filter != .all || row.level == 0)
                        .swipeActions(edge: .trailing) {
                            if row.level > 0 {
                                Button(L("Delete"), systemImage: "trash", role: .destructive) { map.takeOff([row.box.id]) }
                            }
                        }
                }
                .onMove { from, place in
                    guard let first = from.first else { return }
                    let id = rows[first].box.id
                    map.change { $0.drag(id, to: place) }
                }
                .groupedRows()
            }
            .groupedPage()
            .scrollDismissesKeyboard(.interactively)
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView {
                        Label(filter.label, systemImage: "checkmark.circle")
                    } description: {
                        Text("No box is like this now.", bundle: .module)
                    }
                }
            }
            .onChange(of: map.naming?.box, initial: true) { _, box in
                typing = box
                if let box { withAnimation(AmgiMotion.quick) { proxy.scrollTo(box) } }
            }
            .onChange(of: typing) { old, new in
                if let new {
                    if map.naming?.box != new { map.rename(new) }
                } else if let old, map.naming?.box == old {
                    // After Return the next line has the turn already.
                    map.endNaming()
                }
            }
        }
    }
}

private struct MapListRow: View {
    let map: MapModel
    let box: MapBox
    let level: Int
    /// Without the lines above it, a place to the right says nothing.
    let isWhole: Bool
    let typing: FocusState<UUID?>.Binding

    @State private var words: String
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    init(map: MapModel, box: MapBox, level: Int, isWhole: Bool, typing: FocusState<UUID?>.Binding) {
        self.map = map
        self.box = box
        self.level = level
        self.isWhole = isWhole
        self.typing = typing
        _words = State(initialValue: box.title)
    }

    private var isTyping: Bool { map.naming?.box == box.id }

    /// Where it is, when the lines above it are not there.
    private var way: String {
        map.map.parents(of: box.id).dropLast().reversed().map(\.shownName).joined(separator: " › ")
    }

    var body: some View {
        HStack(spacing: AmgiSpacing.sm) {
            if isWhole, level > 0 { fold }
            Circle()
                .fill(map.map.tint(of: box.id).color(in: scheme))
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                if let words = box.lineWords { caption(words) }
                field
                if !isWhole, !way.isEmpty { caption(way) }
                // Without a name it stands in the field already.
                if !box.title.isEmpty, let inside = box.firstLine { caption(inside) }
            }
            numbers
            if level > 0 {
                Button { map.open(box.id) } label: {
                    Image(systemName: "chevron.right")
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.textTertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Open \(box.shownName)"))
            }
        }
        // Deeper ones would leave no room for the words.
        .padding(.leading, isWhole ? CGFloat(min(max(level - 1, 0), 7)) * AmgiSpacing.xl : 0)
        .onChange(of: box.title) { _, title in words = title }
        .onChange(of: isTyping) { _, isTyping in if !isTyping { words = box.title } }
    }

    private var field: some View {
        TextField(box.shownName, text: Binding(get: { words }, set: { new in
            words = new
            // With Scribble the words can be there before the line has its turn.
            if !isTyping { map.rename(box.id) }
            map.typed = new
        }))
        .amgiFont(level < 2 ? .bodyEmphasis : .body)
        .foregroundStyle(palette.textPrimary)
        .focused(typing, equals: box.id)
        .submitLabel(.next)
        .onSubmit(next)
        .onKeyPress(keys: [.tab], phases: .down) { press in
            map.arrange(box.id) { if press.modifiers.contains(.shift) { $0.outdent(box.id) } else { $0.indent(box.id) } }
            return .handled
        }
        .onKeyPress(.upArrow) { go(-1) }
        .onKeyPress(.downArrow) { go(1) }
        .accessibilityIdentifier("map.line")
    }

    private func next() {
        if words.isEmpty, map.naming?.isNew == true {
            // An empty line goes back to the left first, as in a list of Notes.
            if map.map.canOutdent(box.id) { map.arrange(box.id) { $0.outdent(box.id) } } else { map.endNaming() }
        } else if isWhole {
            map.addLine(after: box.id)
        } else {
            map.endNaming()
        }
    }

    private func go(_ step: Int) -> KeyPress.Result {
        let rows = map.map.rows()
        guard isWhole, let place = rows.firstIndex(where: { $0.box.id == box.id }), rows.indices.contains(place + step) else { return .ignored }
        map.rename(rows[place + step].box.id)
        return .handled
    }

    // MARK: Around the words

    private var fold: some View {
        let hasMore = !map.map.children(of: box.id).isEmpty
        return Button { map.arrange(box.id) { $0.setFolded(!box.isFolded, [box.id]) } } label: {
            Image(systemName: box.isFolded ? "chevron.right" : "chevron.down")
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
                .frame(width: 32, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(hasMore ? 1 : 0)
        .disabled(!hasMore)
        .accessibilityHidden(!hasMore)
        .accessibilityLabel(box.isFolded ? L("Unfold") : L("Fold"))
    }

    private func caption(_ words: String) -> some View {
        Text(words)
            .amgiFont(.caption)
            .foregroundStyle(palette.textSecondary)
            .lineLimit(1)
    }

    private var numbers: some View {
        HStack(spacing: AmgiSpacing.md) {
            if box.isFolded { caption(L("\(map.map.hidden(below: box.id)) more")) }
            if let slide = box.slide { caption(L("page \(slide.pageName)")) }
            if let cards = map.known[box.id], cards.count > 0 {
                HStack(spacing: AmgiSpacing.xs) {
                    caption(cards.count.formatted())
                    if let known = cards.known {
                        Image(systemName: known.symbol)
                            .foregroundStyle(known.tint.color(in: scheme))
                            .accessibilityLabel(known.label)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize()
    }
}

/// What can be done with the line that someone types in.
struct MapListBar: View {
    let map: MapModel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            buttons
            ScrollView(.horizontal) { buttons }
                .scrollIndicators(.hidden)
                .clipShape(.capsule)
        }
        .paperBar(in: .capsule)
        .padding(.horizontal, AmgiSpacing.md)
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            MapBarButton(title: L("Undo"), symbol: "arrow.uturn.backward") { map.undo() }
            MapBarButton(title: L("Redo"), symbol: "arrow.uturn.forward") { map.redo() }
            Divider().frame(height: 32)
            MapBarButton(title: L("New Line"), symbol: "plus") {
                if let id = map.naming?.box { map.addLine(after: id) } else { map.addChild(of: map.map.middle.id) }
            }
            .accessibilityIdentifier("map.list.new")
            if let id = map.naming?.box, id != map.map.middle.id {
                arrange(L("Left"), "decrease.indent", id, map.map.canOutdent(id)) { $0.outdent(id) }
                arrange(L("Right"), "increase.indent", id, map.map.canIndent(id)) { $0.indent(id) }
                arrange(L("Up"), "arrow.up", id, map.map.canStep(id, -1)) { $0.step(id, -1) }
                arrange(L("Down"), "arrow.down", id, map.map.canStep(id, 1)) { $0.step(id, 1) }
                MapBarButton(title: L("Delete"), symbol: "trash") { map.takeOff([id]) }
                    .accessibilityIdentifier("map.list.delete")
            }
            if map.naming != nil {
                MapBarButton(title: L("Done"), symbol: "checkmark") { map.endNaming() }
                    .accessibilityIdentifier("map.list.done")
            }
        }
        .padding(.horizontal, AmgiSpacing.md)
    }

    private func arrange(_ title: String, _ symbol: String, _ id: UUID, _ isOn: Bool, _ change: @escaping (inout MindMap) -> Void) -> some View {
        MapBarButton(title: title, symbol: symbol) { map.arrange(id, change) }
            .disabled(!isOn)
    }
}

extension MapBox {
    /// What is in it, in one line.
    var firstLine: String? {
        for part in parts {
            if case .words(let text) = part.content, let line = text.plain.split(separator: "\n").first { return String(line) }
        }
        return parts.isEmpty ? nil : hint
    }

    /// What it is called in a list and in a sentence. A box can do without a
    /// name.
    var shownName: String { title.isEmpty ? firstLine ?? L("Empty Box") : title }

    /// The empty middle of a new map: what comes into it is the name of all.
    var isTopic: Bool { parent == nil && title.isEmpty && parts.isEmpty && inside == nil }
}
