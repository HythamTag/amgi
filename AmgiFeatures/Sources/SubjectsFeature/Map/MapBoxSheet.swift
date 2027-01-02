//
//  MapBoxSheet.swift
//  SubjectsFeature
//

import AnkiKit
import BrowseFeature
import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI
import UIKit

/// What someone wants to do after the sheet of a box is gone.
enum MapBoxWish: Equatable {
    case slide(PageItem.Source)
    case card(MapBox)
    case study(UUID)
    /// With everything below them.
    case studyAll(Set<UUID>)
    case connect(UUID)
    case takeOff(UUID)
    case line(UUID)
    /// Goes to the map in it.
    case enter(UUID)
    /// Puts a map in it.
    case fill(UUID)
    /// The paper beside the map.
    case derivation(UUID)
    /// Of the chosen boxes.
    case copy, duplicate
    /// Below the chosen box.
    case paste
}

/// Everything in one box. It changes the map once, when the sheet closes.
struct MapBoxSheet: View {
    private struct Writing: Identifiable {
        let id: UUID
        var ink: PKDrawing
    }

    private struct Maker: Identifiable {
        /// Of the part.
        let id: UUID
        let model: TypeMakerModel
    }

    let model: DocumentModel
    let map: MapModel
    let canStudy: Bool
    let onWish: (MapBoxWish) -> Void

    @State private var box: MapBox
    @State private var typed: UUID?
    @State private var cursor: [UUID: TypedText.Place] = [:]
    @State private var formula: FormulaSheet.Request?
    @State private var writing: Writing?
    /// The handwriting of a part on its way into type.
    @State private var maker: Maker?
    @State private var pictureSource: PageSource?
    @State private var openedCard: NoteID?
    @State private var error: String?
    @FocusState private var isNaming: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    init(model: DocumentModel, map: MapModel, box: MapBox, canStudy: Bool, onWish: @escaping (MapBoxWish) -> Void) {
        self.model = model
        self.map = map
        self.canStudy = canStudy
        self.onWish = onWish
        var box = box
        if map.opensForWords {
            let words = MapPart(.words(TypedText(lines: [.init()])))
            box.parts.append(words)
            _typed = State(initialValue: words.id)
        }
        _box = State(initialValue: box)
    }

    private var folder: URL { model.folder.url }

    var body: some View {
        NavigationStack {
            List {
                nameSection
                partsSection
                if let slide = box.slide { slideSection(slide) }
                if box.parent != nil, model.maps != nil { insideSection }
                cardsSection
                linesSection
                if box.parent != nil {
                    Section {
                        Button(L("Delete This Box"), systemImage: "trash", role: .destructive) { finish(.takeOff(box.id)) }
                            .foregroundStyle(palette.danger)
                    }
                    .groupedRows()
                }
            }
            .groupedPage()
            .navigationTitle(box.title.isEmpty ? L("Box") : box.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }.accessibilityIdentifier("map.box.done")
                }
            }
            .navigationDestination(item: $openedCard) { CardPage(id: $0) }
        }
        .onDisappear(perform: save)
        .sheet(item: $formula) { FormulaSheet(request: $0) }
        .sheet(item: $writing) { writing in
            MapWritingSheet(ink: writing.ink, tools: model.tools) { put($0, in: writing.id) }
        }
        .sheet(item: $maker) { maker in
            TypeSheet(model: maker.model, folder: model.folder) { text, keeps in
                try put(text, in: maker.id, keeps: keeps)
            }
        }
        .pageImporter($pictureSource, isPicture: true) { picked in
            perform { for one in picked { try add(picture: one) } }
        } onError: {
            error = $0.localizedDescription
        }
        .subjectError($error)
    }

    private var nameSection: some View {
        Section {
            HStack(spacing: AmgiSpacing.md) {
                Circle().fill(map.map.tint(of: box.id).color(in: scheme)).frame(width: 12, height: 12).accessibilityHidden(true)
                TextField(L("Name, If It Needs One"), text: $box.title)
                    .amgiFont(.bodyEmphasis)
                    .focused($isNaming)
                    .submitLabel(.done)
                    .accessibilityIdentifier("map.box.name")
            }
            if let file = box.written, let picture = WritingPictures.shared.picture(at: folder.appending(path: file), pixels: 3) {
                // To see at once whether it was read right.
                paper { Image(uiImage: picture).resizable().scaledToFit().frame(maxHeight: 44) }
                    .accessibilityLabel(L("The name as you wrote it"))
            }
            if box.title.isEmpty, box.lineForName != nil {
                Button(L("First Line Is Its Name"), systemImage: "arrow.up.to.line") { box.nameByFirstLine() }
                    .accessibilityIdentifier("map.name.first")
            } else if box.written != nil, box.parent != nil {
                Button(L("Its Name Is Only Text"), systemImage: "arrow.down.to.line") { box.putNameIntoText() }
                    .accessibilityIdentifier("map.name.none")
            }
        }
        .groupedRows()
    }

    // MARK: What is in it

    private var partsSection: some View {
        Section {
            ForEach($box.parts) { $part in partRow($part) }
                .onMove { box.parts.move(fromOffsets: $0, toOffset: $1) }
            addRow
        } header: {
            Text("In the Box", bundle: .module)
        }
        .groupedRows()
    }

    private func partRow(_ part: Binding<MapPart>) -> some View {
        HStack(alignment: .top, spacing: AmgiSpacing.sm) {
            content(part)
                .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                let id = part.wrappedValue.id, place = box.parts.firstIndex { $0.id == id } ?? 0
                if place > 0 {
                    Button(L("Move Up"), systemImage: "arrow.up") { withAnimation(AmgiMotion.standard) { box.parts.swapAt(place, place - 1) } }
                }
                if place < box.parts.count - 1 {
                    Button(L("Move Down"), systemImage: "arrow.down") { withAnimation(AmgiMotion.standard) { box.parts.swapAt(place, place + 1) } }
                }
                let ink = part.wrappedValue.handwriting
                if let ink {
                    Button(ink.isShown ? L("Turn Into Type…") : L("Read Again…"), systemImage: WritingSign.type) { read(ink.file, in: id) }
                        .accessibilityIdentifier("map.box.read")
                    if !ink.isShown {
                        Button(L("Back to My Writing"), systemImage: WritingSign.back) { perform { try showWriting(ink.file, in: id) } }
                            .accessibilityIdentifier("map.box.back")
                    }
                }
                if case .writing(let file) = part.wrappedValue.content {
                    Button(L("Make It a Side Page"), systemImage: "scroll") { perform { try fold(file, in: id) } }
                }
                Button(L("Delete"), systemImage: "trash", role: .destructive) {
                    withAnimation(AmgiMotion.standard) { box.parts.removeAll { $0.id == id } }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(L("More"))
        }
    }

    @ViewBuilder
    private func content(_ part: Binding<MapPart>) -> some View {
        let id = part.wrappedValue.id
        switch part.wrappedValue.content {
        case .words(let text):
            MapWordsField(text: text, cursor: cursor[id], folder: folder, startsTyping: typed == id) {
                part.wrappedValue.content = .words($0)
            } onFormula: { old, place in
                formula = FormulaSheet.Request(tex: old?.tex ?? "") { tex, picture in
                    perform { try put(tex, picture, in: id, at: place, replaces: old != nil) }
                }
            } onPasteMarkdown: { await model.typedMarkdown($0, source: $1) }
        case .formula(let tex, let file):
            Button {
                formula = FormulaSheet.Request(tex: tex, ink: part.wrappedValue.ink(in: model.folder)) { tex, picture in
                    perform { try change(id, to: tex, picture) }
                }
            } label: {
                let size = fitted(part.wrappedValue.size, height: 160)
                paper {
                    if let picture = FormulaPictures.shared.picture(at: folder.appending(path: file), size: size, colour: .black, pixels: 3) {
                        Image(uiImage: picture).resizable().frame(width: size.width, height: size.height)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Formula: \(tex)"))
        case .picture(let file, _):
            if let picture = ItemPictures.shared.picture(at: folder.appending(path: file)) {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 220)
                    .clipShape(.rect(cornerRadius: AmgiSpacing.sm))
                    .accessibilityLabel(L("Picture"))
            }
        case .writing(let file):
            Button {
                let ink = (try? Data(contentsOf: folder.appending(path: file))).flatMap { try? PKDrawing(data: $0) }
                writing = Writing(id: id, ink: ink ?? PKDrawing())
            } label: {
                paper {
                    if let picture = WritingPictures.shared.picture(at: folder.appending(path: file), pixels: 3) {
                        Image(uiImage: picture).resizable().scaledToFit().frame(maxHeight: 200)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("My Writing"))
        case .derivation(let derivation, let title, let source):
            Button { finish(.derivation(derivation)) } label: {
                HStack(spacing: AmgiSpacing.md) {
                    Label(title.isEmpty ? SidePageKind.of(part.wrappedValue.kind).name : title, systemImage: "scroll")
                    Spacer(minLength: 0)
                    let pages = MapDerivation.pages(of: part.wrappedValue.size)
                    if let source {
                        Text(source.name).lineLimit(1).foregroundStyle(palette.textSecondary)
                    } else if pages > 1 {
                        Text("\(pages) pages", bundle: .module).foregroundStyle(palette.textSecondary)
                    }
                    Image(systemName: "chevron.forward").foregroundStyle(palette.textSecondary).accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .accessibilityIdentifier("map.box.derivation.open")
        }
    }

    /// Ink and formulas are made for paper.
    private func paper(@ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(AmgiSpacing.sm)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiSpacing.sm))
            .contentShape(.rect)
    }

    private func fitted(_ size: CGSize, height: CGFloat) -> CGSize {
        let factor = min(1, height / max(size.height, 1), 440 / max(size.width, 1))
        return CGSize(width: size.width * factor, height: size.height * factor)
    }

    /// All of them at once: what is behind an edge is not found.
    private var addRow: some View {
        HStack(spacing: AmgiSpacing.xs) {
            Button {
                let part = MapPart(.words(TypedText(lines: [.init()])))
                typed = part.id
                box.parts.append(part)
            } label: { addLabel(L("Text"), "character.textbox") }
                .accessibilityIdentifier("map.box.text")
            Button {
                formula = FormulaSheet.Request { tex, picture in
                    perform {
                        let file = try model.folder.addItemFile(picture.data, kind: "formula", type: "pdf")
                        box.parts.append(MapPart(.formula(tex: tex, file: file), size: size(of: picture)))
                    }
                }
            } label: { addLabel(L("Formula"), "function") }
                .accessibilityIdentifier("map.box.formula")
            Button {
                let new = UUID()
                var part = MapPart(.derivation(id: new, title: "", source: nil))
                part.kind = SidePageKind.next().id
                box.parts.append(part)
                finish(.derivation(new))
            } label: { addLabel(L("Side Page"), "scroll") }
                .accessibilityIdentifier("map.box.derivation")
            Button { writing = Writing(id: UUID(), ink: PKDrawing()) } label: { addLabel(L("Writing"), "pencil.tip") }
                .accessibilityIdentifier("map.box.writing")
            Menu { PageSourceButtons(isPicture: true) { pictureSource = $0 } } label: { addLabel(L("Picture"), "photo") }
                .accessibilityIdentifier("map.box.picture")
        }
        .buttonStyle(.borderless)
    }

    private func addLabel(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: AmgiSpacing.xxs) {
            Image(systemName: symbol).amgiFont(.body).frame(height: 22).accessibilityHidden(true)
            Text(title).amgiFont(.caption).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(palette.accent)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(palette.accentSoft, in: .rect(cornerRadius: AmgiRadius.small))
        .contentShape(.rect)
    }

    private func size(of picture: FormulaPicture) -> CGSize {
        CGSize(width: picture.size.width * FormulaPage.onPaper, height: picture.size.height * FormulaPage.onPaper)
    }

    // MARK: Slide, cards and lines

    private func slideSection(_ slide: PageItem.Source) -> some View {
        Section {
            Button { finish(.slide(slide)) } label: {
                LabeledContent {
                    Image(systemName: "chevron.forward").accessibilityHidden(true)
                } label: {
                    Label(L("\(slide.name), page \(slide.pageName)"), systemImage: "doc.text.magnifyingglass")
                }
            }
            .accessibilityIdentifier("map.box.slide")
        } header: {
            Text("Slide", bundle: .module)
        }
        .groupedRows()
    }

    private var insideSection: some View {
        Section {
            if let inside = box.inside {
                Button { finish(.enter(box.id)) } label: {
                    LabeledContent {
                        Image(systemName: "chevron.forward").accessibilityHidden(true)
                    } label: {
                        Label(inside.name, systemImage: NotebookKind.map.symbol)
                    }
                }
                .accessibilityIdentifier("map.box.inside")
                Button(L("Take the Map Out"), systemImage: "minus.circle") { box.inside = nil }
            } else {
                Button(L("Put a Map Inside…"), systemImage: NotebookKind.map.symbol) { finish(.fill(box.id)) }
                    .accessibilityIdentifier("map.box.fill")
            }
        } header: {
            Text("Map Inside", bundle: .module)
        } footer: {
            if box.inside != nil { Text("The map stays in the folder when you take it out of this box.", bundle: .module) }
        }
        .groupedRows()
    }

    private var cardsSection: some View {
        Section {
            CardRows(ids: box.cards.map { NoteID($0) }, opened: $openedCard, removeTitle: L("Take Out of This Box")) { note in
                box.cards.removeAll { $0 == note.rawValue }
            }
            if box.cards.isEmpty {
                Text("No cards yet", bundle: .module).foregroundStyle(palette.textSecondary)
            }
            Button(L("New Card…"), systemImage: "plus") { finish(.card(box)) }
                .accessibilityIdentifier("map.box.card")
            if canStudy, !box.cards.isEmpty {
                Button(box.cards.count == 1 ? L("Study This Card") : L("Study These \(box.cards.count)"), systemImage: "play") {
                    finish(.study(box.id))
                }
            }
        } header: {
            Text("Cards", bundle: .module)
        }
        .groupedRows()
    }

    private var linesSection: some View {
        Section {
            ForEach([map.map.line(box.id)].compactMap(\.self) + map.map.lines(of: box.id)) { line in
                Button { finish(.line(line.id)) } label: {
                    LabeledContent {
                        Image(systemName: "chevron.forward").accessibilityHidden(true)
                    } label: {
                        let other = map.map[line.from == box.id ? line.to : line.from]?.shownName ?? ""
                        Text(line.words.isEmpty ? other : line.from == box.id ? "\(line.words) \(other)" : "\(other) \(line.words)")
                            .foregroundStyle(palette.textPrimary)
                    }
                }
                .accessibilityIdentifier("map.box.line")
            }
            Button(L("Connect With…"), systemImage: "point.topleft.down.to.point.bottomright.curvepath") { finish(.connect(box.id)) }
        } header: {
            Text("Lines", bundle: .module)
        }
        .groupedRows()
    }

    // MARK: Changes

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }

    private func change(_ id: UUID, _ change: (inout MapPart) -> Void) {
        guard let place = box.parts.firstIndex(where: { $0.id == id }) else { return }
        change(&box.parts[place])
    }

    private func change(_ id: UUID, to tex: String, _ picture: FormulaPicture) throws {
        let file = try model.folder.addItemFile(picture.data, kind: "formula", type: "pdf")
        change(id) {
            $0.content = .formula(tex: tex, file: file)
            $0.size = size(of: picture)
            $0.scale = nil
            // A pencil on the formula brings back what was written last.
            $0.written = MapWritten.file(of: tex, in: model.folder) ?? $0.written
        }
    }

    private func put(_ tex: String, _ picture: FormulaPicture, in id: UUID, at place: TypedText.Place, replaces: Bool) throws {
        let file = try model.folder.addItemFile(picture.data, kind: "formula", type: "pdf")
        change(id) { part in
            guard case .words(var text) = part.content else { return }
            cursor[id] = text.put(TypedText.Formula(tex: tex, file: file, size: picture.size, depth: picture.depth), at: place, replaces: replaces)
            part.content = .words(text)
        }
    }

    private func add(picture: PickedPage) throws {
        guard let made = ItemPicture.made(from: picture.data) else { throw SubjectFileError.noPicture(picture.name) }
        let file = try model.folder.addItemFile(made.data, kind: "picture", type: "jpg")
        box.parts.append(MapPart(.picture(file: file, source: nil), size: made.size))
    }

    /// Without a line on it, the paper goes away again.
    private func put(_ ink: PKDrawing, in id: UUID) {
        guard !ink.strokes.isEmpty else { return box.parts.removeAll { $0.id == id } }
        perform {
            let part = try MapPart(folding: ink, id: id, in: model.folder)
            if let place = box.parts.firstIndex(where: { $0.id == id }) { box.parts[place] = part } else { box.parts.append(part) }
        }
    }

    // MARK: From handwriting

    private func drawing(_ file: String) throws -> PKDrawing { try PKDrawing(data: Data(contentsOf: folder.appending(path: file))) }

    private func read(_ file: String, in id: UUID) {
        perform {
            let typeMaker = TypeMakerModel(strokes: try drawing(file).strokes, page: 0, isDark: false)
            typeMaker.letters = map.map.letters(of: box).textFont
            maker = Maker(id: id, model: typeMaker)
        }
    }

    private func showWriting(_ file: String, in id: UUID) throws {
        let size = try drawing(file).bounds.size
        change(id) { $0 = MapPart(id: id, .writing(file: file), size: size) }
    }

    /// - Parameter keeps: the handwriting stays, and the type comes below it.
    private func put(_ text: TypedText, in id: UUID, keeps: Bool) throws {
        guard let place = box.parts.firstIndex(where: { $0.id == id }), let ink = box.parts[place].handwriting
        else { throw TypeMakerError.selectionChanged }
        var text = text
        text.size = 20
        // One formula alone gets the strip of a formula.
        let formula = text.lines.count == 1 && text.lines[0].style == .text && text.lines[0].parts.count == 1 ? text.formulas.first : nil
        let part = if let formula {
            MapPart(
                id: keeps ? UUID() : id, .formula(tex: formula.tex, file: formula.file),
                size: CGSize(width: formula.size.width * FormulaPage.onPaper, height: formula.size.height * FormulaPage.onPaper), written: ink.file
            )
        } else {
            MapPart(id: keeps ? UUID() : id, .words(text), written: ink.file)
        }
        if keeps { box.parts.insert(part, at: place + 1) } else { box.parts[place] = part }
    }

    private func fold(_ file: String, in id: UUID) throws {
        let data = try Data(contentsOf: folder.appending(path: file)), derivation = UUID()
        try model.folder.save(data, for: .derivation(derivation))
        change(id) {
            $0.content = .derivation(id: derivation, title: "", source: nil)
            $0.kind = SidePageKind.next().id
        }
    }

    private func save() {
        // Empty words are nothing to see.
        box.parts.removeAll { if case .words(let text) = $0.content { text.isEmpty } else { false } }
        let new = box, isOther = map.map[new.id].map { $0.parts != new.parts || $0.title != new.title } ?? false
        defer { if isOther { map.pen.fit(new.id, on: map) } }
        map.change { map in
            map.change(new.id) {
                $0.title = new.title.trimmingCharacters(in: .whitespacesAndNewlines)
                $0.written = new.written
                $0.parts = new.parts
                $0.cards = new.cards
            }
        }
    }

    private func finish(_ wish: MapBoxWish) {
        save()
        var wish = wish
        if case .card = wish { wish = .card(box) }
        dismiss()
        onWish(wish)
    }
}

extension MapPart {
    /// Handwriting, as small as it can be on the map and still be read.
    init(_ ink: PKDrawing, id: UUID = UUID(), in folder: WritingFolder) throws {
        let file = try folder.addItemFile(ink.dataRepresentation(), kind: "writing", type: "ink")
        self.init(id: id, .writing(file: file), size: ink.bounds.size)
    }
}

/// Words with formulas between them, as on a page.
private struct MapWordsField: UIViewRepresentable {
    let text: TypedText
    let cursor: TypedText.Place?
    let folder: URL
    let startsTyping: Bool
    let onChange: (TypedText) -> Void
    let onFormula: (TypedText.Formula?, TypedText.Place) -> Void
    let onPasteMarkdown: @MainActor (AnswerText, String) async -> TypedText

    @Environment(\.palette) private var palette

    func makeUIView(context: Context) -> ItemTextView {
        let look = TypedLook(colour: UIColor(palette.textPrimary), width: 400, folder: folder, pixels: 3)
        let view = ItemTextView(text, look: look)
        view.layer.borderWidth = 0
        view.onChange = onChange
        view.onFormula = onFormula
        view.onPasteMarkdown = onPasteMarkdown
        if startsTyping { Task { view.becomeFirstResponder() } }
        return view
    }

    func updateUIView(_ view: ItemTextView, context: Context) {
        view.onChange = onChange
        view.onFormula = onFormula
        view.onPasteMarkdown = onPasteMarkdown
        if let cursor { view.show(text, cursor: cursor) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: ItemTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        view.show(scale: 1, width: width - 2 * PageItem.padding)
        return CGSize(width: width, height: max(view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height + PageItem.padding, 44))
    }
}

/// A sheet of paper for the handwriting in a box.
private struct MapWritingSheet: View {
    let tools: WritingTools
    let onDone: (PKDrawing) -> Void

    @State private var ink: PKDrawing
    private let first: PKDrawing
    @Environment(\.dismiss) private var dismiss

    init(ink: PKDrawing, tools: WritingTools, onDone: @escaping (PKDrawing) -> Void) {
        first = ink
        self.tools = tools
        self.onDone = onDone
        _ink = State(initialValue: ink)
    }

    var body: some View {
        NavigationStack {
            PaperCanvas(drawing: first, tools: tools, width: DerivationPanel.paperWidth) { ink = $0 }
                .ignoresSafeArea(edges: .bottom)
                .penBar(tools)
                .navigationTitle(L("My Writing"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Done")) {
                            onDone(ink)
                            dismiss()
                        }
                        .accessibilityIdentifier("map.writing.done")
                    }
                }
        }
        // A stroke near the edge must not throw the writing away.
        .interactiveDismissDisabled()
    }
}
