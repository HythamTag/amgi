//
//  MapChrome.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import Handwriting
import SwiftUI
import Theme
import UI

/// Everything around the boxes of a map: the bar below them, hints above them,
/// and the sheets of a box and of a line.
struct MapChrome: ViewModifier {
    /// The colours are read again after every change of the collection, and
    /// when a box gets other cards.
    private struct KnownKey: Equatable {
        let generation: Int?
        let cards: [UUID: [Int64]]
        let about: UUID?
        let inside: [UUID: PageItem.Source]
    }

    let model: DocumentModel
    let onStudy: ((DeckID) -> Void)?
    let onCard: (MapBox) -> Void
    let onSlide: (PageItem.Source) -> Void
    let onTomorrow: ([Int64]) -> Void
    /// What happened, with the way back.
    let onDone: (String, @escaping () -> Void) -> Void

    @State private var wish: MapBoxWish?
    /// All cards of its lecture, by page.
    @State private var lecture: [Int: [SlideCard]] = [:]
    /// All PDFs of its folder, for the map of a folder.
    @State private var folder: [FolderLecture] = []
    @State private var showsMissing = false
    @State private var error: String?
    @AppStorage(MapPenModel.Keys.knows) private var knowsPen = false
    @AppStorage(MapPenModel.Keys.hands) private var knowsHands = false
    @AppStorage(MapPenModel.Keys.draws) private var drawsBoxes = true
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        if let map = model.map {
            content
                .overlay(alignment: .top) { if !model.isLooping, model.found == nil { hint(map) } }
                .overlay(alignment: .bottom) { controls(map) }
                .overlay(alignment: .bottomLeading) {
                    if sizeClass != .compact, model.clock == nil {
                        missingButton(map).padding(.leading, AmgiSpacing.md).padding(.bottom, max(model.tools.room, AmgiSpacing.md))
                    }
                }
                .sheet(isPresented: $showsMissing) {
                    NotOnMapSheet(map: map, about: map.map.about, cards: missing(on: map), lectures: map.map.missing(folder)) { put($0, on: map) }
                }
                .sheet(item: Binding(get: { map.cardsWish }, set: { map.cardsWish = $0 })) { wish in
                    MapCardsSheet(map.map.drafts(in: wish.boxes), deckID: model.deckID, folder: model.folder.url) { made($0, in: $1, on: map) }
                }
                .sheet(item: Binding(get: { map.map[map.fills] }, set: { if $0 == nil { map.fills = nil } })) { box in
                    if let maps = model.maps {
                        MapInsideSheet(map: map, maps: maps, own: model.file, box: box) { error = $0.localizedDescription }
                    }
                }
                .sheet(item: Binding(get: { map.map[map.opened] }, set: { if $0 == nil { map.opened = nil } }), onDismiss: {
                    map.opensForWords = false
                    grant(on: map)
                }) { box in
                    MapBoxSheet(model: model, map: map, box: box, canStudy: onStudy != nil) { wish = $0 }
                }
                .sheet(item: Binding(get: { map.map.line(map.line) }, set: { if $0 == nil { map.line = nil } })) { line in
                    MapLineSheet(map: map, line: line)
                }
                .fullScreenCover(item: Binding(get: { map.memory }, set: { map.memory = $0 })) { memory in
                    MemoryMapView(memory: memory) { test in
                        map.memory = nil
                        if let test { map.setTest(test) }
                    }
                }
                .task(id: KnownKey(
                    generation: model.cards?.generation, cards: cards(of: map), about: map.map.about?.document,
                    inside: Dictionary(uniqueKeysWithValues: map.map.boxes.compactMap { box in box.inside.map { (box.id, $0) } })
                )) { await read(map) }
                .onChange(of: onStudy != nil, initial: true) { _, canStudy in map.canStudy = canStudy }
                .onChange(of: map.wish) { _, new in
                    guard let new else { return }
                    map.wish = nil
                    grant(new, on: map)
                }
                .task(id: map.note) {
                    guard map.note != nil else { return }
                    try? await Task.sleep(for: .seconds(6))
                    if !Task.isCancelled { map.note = nil }
                }
                .subjectError($error)
        } else {
            content
        }
    }

    // MARK: Around the map

    @ViewBuilder
    private func hint(_ map: MapModel) -> some View {
        if map.connecting != nil {
            DocumentHint(map.goesUnder ? L("Tap the box it goes under") : L("Tap the box to connect it with")) {
                Button(L("Cancel")) { map.connecting = nil }
            }
        } else if map.isChoosing {
            DocumentHint(map.chosen.count > 1 ? L("\(map.chosen.count) boxes") : L("Tap the other boxes")) {
                Button(L("Done")) { map.stopChoosing() }
                    .accessibilityIdentifier("map.done")
            }
        } else if let focus = map.map[map.focus] {
            DocumentHint(L("Only “\(focus.shownName)”")) {
                Button(L("Show All")) { map.setFocus(nil) }
            }
        } else if model.mode == .write, !knowsPen, drawsBoxes, map.naming == nil, !map.hasBar, map.chosen.isEmpty {
            DocumentHint(L("Write anywhere, or draw a box first. A line out of a box makes the next one.")) {
                Button(L("Got It")) { knowsPen = true }
            }
            .accessibilityIdentifier("map.pen.hint")
        } else if model.mode == .write, !knowsHands, map.one != nil, !map.hasBar, map.naming == nil {
            DocumentHint(L("Drag the box to move it. Two fingers change its size.")) {
                Button(L("Got It")) { knowsHands = true }
            }
            .accessibilityIdentifier("map.hands.hint")
        }
    }

    private func controls(_ map: MapModel) -> some View {
        VStack(spacing: 0) {
            FeedbackToast(feedback: map.note, onUndo: { map.undo() }, onDismiss: { map.note = nil })
                .padding(.bottom, AmgiSpacing.md)
            if sizeClass == .compact { missingButton(map).padding(.bottom, AmgiSpacing.sm) }
            if model.hasMapBar {
                MapBar(model: model, map: map, onTomorrow: model.cards == nil ? nil : onTomorrow)
                    .transition(AmgiMotion.slide(from: .bottom))
            }
        }
        .padding(.bottom, model.hasMapBar ? 0 : model.tools.room)
        .animation(AmgiMotion.standard, value: model.hasMapBar)
        .animation(AmgiMotion.momentum, value: map.note)
    }

    /// Cards that were made on the slides after the map.
    @ViewBuilder
    private func missingButton(_ map: MapModel) -> some View {
        let count = missing(on: map).values.reduce(map.map.missing(folder).count) { $0 + $1.count }
        if count > 0, model.mode == .write, !model.isLooping, model.openDerivation == nil, !map.hasBar, map.naming == nil {
            Button { showsMissing = true } label: {
                HStack(spacing: AmgiSpacing.sm) {
                    Image(systemName: "tray.and.arrow.down").foregroundStyle(palette.accent)
                    Text("Not on the map", bundle: .module).foregroundStyle(palette.textPrimary)
                    Text(count, format: .number).monospacedDigit().foregroundStyle(palette.textSecondary)
                }
                .amgiFont(.body)
                .padding(.horizontal, AmgiSpacing.lg)
                .frame(minHeight: 44)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .paperBar(in: .capsule)
            .accessibilityIdentifier("map.missing")
        }
    }

    // MARK: Cards

    private func made(_ saved: [UUID: SavedCard], in deck: String, on map: MapModel) {
        guard let cards = model.cards else { return }
        map.stopChoosing()
        Task { await cards.put(saved.mapValues(\.note), into: map, of: model) }
        onDone(deck.isEmpty ? L("\(saved.count) cards added") : L("\(saved.count) cards added to \(deck)")) {
            Task { await cards.takeBack(Array(saved.values), from: map, of: model) }
        }
    }

    private func missing(on map: MapModel) -> [Int: [SlideCard]] {
        let here = Set(map.map.boxes.flatMap(\.cards))
        return lecture.mapValues { $0.filter { !here.contains($0.id.rawValue) } }.filter { !$0.value.isEmpty }
    }

    private func cards(of map: MapModel) -> [UUID: [Int64]] {
        Dictionary(uniqueKeysWithValues: map.map.boxes.filter { !$0.cards.isEmpty }.map { ($0.id, $0.cards) })
    }

    /// - Parameter lectures: those of a folder without their boxes yet.
    private func put(_ lectures: [FolderLecture], on map: MapModel) {
        guard let maps = model.maps else { return }
        do {
            let lectures = try maps.withIdentities(lectures)
            map.change { $0.add(lectures) }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func read(_ map: MapModel) async {
        if let about = map.map.about, let cards = model.cards { lecture = await cards.cards(about: about) }
        if let maps = model.maps, !Task.isCancelled {
            if map.map.isOfFolder { folder = maps.lectures() }
            var inside = await maps.readInside(map.map)
            guard !Task.isCancelled else { return }
            map.setInside(inside)
            // On the map of a folder a box stands for all cards of its lecture.
            if map.map.isOfFolder, let cards = model.cards {
                for box in map.map.boxes {
                    guard let slide = box.slide, inside[box.id] != nil else { continue }
                    let all = await cards.cards(about: slide).values.joined().map(\.id.rawValue)
                    inside[box.id]?.cards += all
                }
                guard !Task.isCancelled else { return }
                map.setInside(inside)
            }
        }
        // Without the collection a map still works, only without its colours.
        let inside = map.inside.mapValues(\.cards), all = Set(cards(of: map).values.joined()).union(inside.values.joined())
        guard let notes = try? await MapNotes.read(Array(all)), !Task.isCancelled else { return }
        map.setKnown(notes.all(of: map.map, inside: inside))
    }

    // MARK: Wishes

    /// Only once the sheet is gone: nothing else can come before that.
    private func grant(on map: MapModel) {
        guard let wish else { return }
        self.wish = nil
        grant(wish, on: map)
    }

    private func grant(_ wish: MapBoxWish, on map: MapModel) {
        switch wish {
        case .slide(let source): onSlide(source)
        case .card(let box): onCard(map.map[box.id] ?? box)
        case .study(let id): if let onStudy, let box = map.map[id] { model.study(box.cards, onStudy) }
        case .studyAll(let boxes): if let onStudy { model.study(map.cards(below: boxes), onStudy) }
        case .connect(let id):
            map.setStyle(.map)
            map.connecting = id
        case .takeOff(let id): map.takeOff([id])
        case .line(let id): map.line = id
        case .enter(let id): map.enter(id)
        case .fill(let id): map.fills = id
        case .derivation(let id): map.openDerivation(id, on: model)
        case .copy: perform { try map.copyChosen() }
        case .duplicate: perform { try map.duplicateChosen() }
        case .paste: perform { _ = try model.paste() }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

extension DocumentModel {
    func study(_ notes: [Int64], _ start: @escaping (DeckID) -> Void) {
        Task {
            if let deck = await cards?.study(notes.map { NoteID($0) }) { start(deck) }
        }
    }
}

/// A sentence at the upper edge with one button.
struct DocumentHint<Action: View>: View {
    private let text: String
    private let action: Action

    @Environment(\.palette) private var palette

    init(_ text: String, @ViewBuilder action: () -> Action) {
        self.text = text
        self.action = action()
    }

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            Text(text)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
            action
                .amgiFont(.body)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, AmgiSpacing.xl)
        .paperBar(in: .capsule)
        .padding(.top, AmgiSpacing.md)
    }
}

/// The boxes of a map below each other, to go straight to one.
struct MapOutline: View {
    let map: MapModel
    let onChoose: (MapBox) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        List {
            ForEach(map.map.rows(all: true), id: \.box.id) { row in
                Button { onChoose(row.box) } label: {
                    HStack(spacing: AmgiSpacing.md) {
                        Circle().fill(map.map.tint(of: row.box.id).color(in: scheme)).frame(width: 10, height: 10).accessibilityHidden(true)
                        Text(row.box.shownName)
                            .amgiFont(row.level == 0 ? .bodyEmphasis : .body)
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        if let slide = row.box.slide {
                            Text("page \(slide.pageName)", bundle: .module)
                                .amgiFont(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    // Deeper ones would leave no room for the words.
                    .padding(.leading, CGFloat(min(row.level, 6)) * AmgiSpacing.lg)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .groupedRows()
        }
        .groupedPage()
    }
}
