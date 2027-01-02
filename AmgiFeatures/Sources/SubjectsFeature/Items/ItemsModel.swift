//
//  ItemsModel.swift
//  SubjectsFeature
//

import AppCore
import Foundation
import Handwriting
import PDFKit
import PencilKit
import Theme
import UIKit

/// A place for something new. Without a point it is the middle of the screen.
struct PageSpot: Equatable, Sendable {
    var page: Int
    var point: CGPoint
}

/// What needs more than the page itself.
enum ItemWish: Identifiable, Equatable {
    /// A new formula, or another one instead of `item`.
    case formula(PageSpot, item: PageItem?)
    /// A new formula among the words of an item, or another one instead of the
    /// one right before that place.
    case formulaInWords(PageItem, TypedText.Place, old: TypedText.Formula?)
    /// A new formula in a box of a map.
    case formulaInBox(UUID)
    case card(PageItem)
    /// Handwriting and things in one frame.
    case type(Picked), cardOf(Picked)
    /// A piece of the page with everything that is on it.
    case piece(PieceMenu.Choice, Piece)
    /// Only its writing becomes type.
    case typeOf(Piece)
    /// An answer becomes a card with the piece as its question. My own words
    /// are part of the question.
    case answer(AnswerText, Piece, question: String?)
    case paste(PageSpot)
    case source(PageItem.Source)
    /// Goes to the lecture and makes its map.
    case lectureMap(PageItem.Source)
    /// The question of a new card. Its answer comes next.
    case question(Piece)
    /// The card that waited for its answer.
    case goOn(CardMakerModel)

    /// By what it is about: a card in the making can't be compared.
    static func == (one: ItemWish, other: ItemWish) -> Bool { one.id == other.id }

    var id: String {
        switch self {
        case .formula(_, let item): "formula\(item?.id.uuidString ?? "")"
        case .formulaInWords(let item, let place, _): "words\(item.id)\(place)"
        case .formulaInBox(let box): "box\(box)"
        case .card(let item): "card\(item.id)"
        case .type(let picked): "type\(picked.rect)"
        case .cardOf(let picked): "cardOf\(picked.rect)"
        case .piece(let choice, let piece): "\(choice)\(piece.id)"
        case .typeOf(let piece): "typeOf\(piece.id)"
        case .answer(_, let piece, _): "answer\(piece.id)"
        case .paste(let spot): "paste\(spot.point)"
        case .source(let source): "source\(source.file)\(source.page)"
        case .lectureMap(let source): "lectureMap\(source.file)"
        case .question(let piece): "question\(piece.id)"
        case .goOn(let maker): "goOn\(ObjectIdentifier(maker))"
        }
    }
}

/// Typed words, sticky notes, formulas and pictures on the pages.
extension DocumentModel {
    func items(on page: Int) -> [PageItem] { index.items.filter { $0.page == page } }

    func item(_ id: UUID?) -> PageItem? { id.flatMap { id in index.items.first { $0.id == id } } }

    /// Words at the end of a page move up, and a page that is too short for
    /// them becomes longer.
    func placed(_ item: PageItem) -> PageItem {
        var new = item.fitted()
        if new.text != nil {
            let missing = new.rect.height + 60 - layout.paper(of: new.page).height
            if missing > 0 { addSpace(below: new.page, atLeast: missing) }
        }
        new.rect = PageItem.inside(new.rect, of: layout.paper(of: new.page))
        return new
    }

    /// The middle of the screen, or of the page when nothing is on screen yet.
    var middleSpot: PageSpot {
        if let spot = middle?() { return spot }
        let size = layout.pages.indices.contains(currentPage) ? layout.pages[currentPage].size : .zero
        return PageSpot(page: currentPage, point: CGPoint(x: size.width / 2, y: min(size.height / 2, 500)))
    }

    // MARK: New things

    func addText(at spot: PageSpot? = nil) {
        let spot = spot ?? middleSpot
        let paper = layout.paper(of: spot.page), width = min(PageItem.textWidth, paper.maxX - spot.point.x.clamped(to: paper.minX...500))
        add(.text(TypedText(lines: [.init()])), size: CGSize(width: width, height: 50), at: spot, typing: true)
    }

    /// With the keyboard at once, as a new note has it everywhere. The pencil
    /// puts it away and writes on the note.
    func addNote(at spot: PageSpot? = nil) {
        let side = PageItem.noteSide
        add(.note(TypedText(lines: [.init()])), size: CGSize(width: side, height: side), at: spot ?? middleSpot, typing: true)
    }

    func addFormula(_ tex: String, picture: FormulaPicture, at spot: PageSpot) throws {
        let file = try folder.addItemFile(picture.data, kind: "formula", type: "pdf")
        let factor = FormulaPage.onPaper
        add(.formula(tex: tex, file: file), size: CGSize(width: picture.size.width * factor, height: picture.size.height * factor), at: spot)
    }

    /// Among typed words. The typing goes on behind it.
    func put(_ tex: String, picture: FormulaPicture, in item: PageItem, at place: TypedText.Place, replaces: Bool) throws {
        let file = try folder.addItemFile(picture.data, kind: "formula", type: "pdf")
        // A box without a word went away while the formula was made.
        var new = self.item(item.id) ?? item
        guard var text = new.text else { return }
        let end = text.put(TypedText.Formula(tex: tex, file: file, size: picture.size, depth: picture.depth), at: place, replaces: replaces)
        new.text = text
        if self.item(new.id) == nil { setItems(items(on: new.page) + [placed(new)], on: key(of: new.page)) } else { change(new) }
        if let item = self.item(new.id), mode == .write { type(in: item, at: end) }
    }

    /// The new formula stays as large as the old one was.
    func change(_ item: PageItem, to tex: String, picture: FormulaPicture) throws {
        guard case .formula(_, let old) = item.content else { return }
        let file = try folder.addItemFile(picture.data, kind: "formula", type: "pdf")
        var new = item
        let before = folder.formulaSize(old)
        let factor = before.width > 0 ? item.rect.width / before.width : FormulaPage.onPaper
        new.content = .formula(tex: tex, file: file)
        new.rect.size = CGSize(width: picture.size.width * factor, height: picture.size.height * factor)
        new.rect = PageItem.inside(new.rect, of: layout.paper(of: item.page))
        change(new)
    }

    func addPicture(_ data: Data, name: String, source: PageItem.Source? = nil, at spot: PageSpot) throws {
        guard let picture = ItemPicture.made(from: data) else { throw SubjectFileError.noPicture(name) }
        let file = try folder.addItemFile(picture.data, kind: "picture", type: "jpg")
        add(.picture(file: file, source: source), size: picture.size, at: spot)
    }

    /// Words from another app.
    func addWords(_ words: String, at spot: PageSpot) {
        add(.text(TypedText(plain: words)), size: CGSize(width: PageItem.textWidth, height: 50), at: spot)
    }

    func add(_ content: PageItem.Content, size: CGSize, at spot: PageSpot, colour: String? = nil, typing: Bool = false) {
        let page = layout.paper(of: spot.page)
        guard page != .zero else { return }
        var rect = PageItem.rect(for: size, around: spot.point, on: page)
        // Not exactly on top of the last one.
        let taken = Set(items(on: spot.page).map { Corner($0.rect.origin) })
        while taken.contains(Corner(rect.origin)), rect.maxX + 24 < page.maxX, rect.maxY + 24 < page.maxY {
            rect = rect.offsetBy(dx: 24, dy: 24)
        }
        // A map has room everywhere, and a new thing covers no box.
        if let map { rect = Self.free(rect, among: Array(map.plan.rects.values) + items(on: spot.page).map(\.shownRect), on: page.size) }
        let item = placed(PageItem(page: spot.page, rect: rect, content: content, colour: colour))
        // Empty words are nothing yet: they can be undone once they are typed.
        if typing {
            changeIndex { $0.items.append(item) }
            type(in: item, isNew: true)
        } else {
            setItems(items(on: spot.page) + [item], on: key(of: spot.page))
            chosenItem = item.id
        }
    }

    private struct Corner: Hashable {
        var x: Int, y: Int
        init(_ point: CGPoint) { x = Int(point.x.rounded()); y = Int(point.y.rounded()) }
    }

    // MARK: Changes

    /// All changes end here, so that each one can be undone.
    func setItems(_ new: [PageItem], on key: InkKey) {
        guard let page = (0..<pageCount).first(where: { self.key(of: $0) == key }) else { return }
        let old = items(on: page)
        guard new != old else { return }
        put(new, on: page)
        allowUndo(to: old, on: key)
        contentChanged(on: page)
    }

    private func put(_ new: [PageItem], on page: Int) {
        changeIndex { index in
            index.items.removeAll { $0.page == page }
            index.items += new.renumbered { _ in page }
        }
        if let chosenItem, item(chosenItem) == nil { self.chosenItem = nil }
        checkPicked()
    }

    private func allowUndo(to old: [PageItem], on key: InkKey) {
        history?(key)?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.setItems(old, on: key) }
        }
    }

    func change(_ item: PageItem) {
        let item = placed(item)
        setItems(items(on: item.page).map { $0.id == item.id ? item : $0 }, on: key(of: item.page))
    }

    /// With the ink on a sticky note or a picture. Nobody could tell later
    /// what it was about.
    func delete(_ item: PageItem) {
        let load = item.isPaper ? load(on: item) : ItemLoad(), key = key(of: item.page)
        let left = items(on: item.page).filter { $0.id != item.id && !load.items.contains($0.id) }
        guard !load.ink.isEmpty else { return setItems(left, on: key) }
        let ink = drawing(for: key).strokes.enumerated().filter { !load.ink.contains($0.offset) }.map(\.element)
        set(PKDrawing(strokes: ink), items: left, on: key)
    }

    func duplicate(_ item: PageItem) {
        // The writing comes back once, not twice.
        let copy = PageItem(page: item.page, rect: item.rect, content: item.content, colour: item.colour)
            .moved(by: CGSize(width: 24, height: 24), on: layout.paper(of: item.page))
        setItems(items(on: item.page) + [copy], on: key(of: item.page))
        chosenItem = copy.id
    }

    // MARK: Typing

    /// Without a place the cursor is behind the last letter.
    func type(in item: PageItem, isNew: Bool = false, at place: TypedText.Place? = nil) {
        guard item.text != nil else { return }
        endTyping()
        stopChoosing()
        let before = items(on: item.page).filter { !isNew || $0.id != item.id }
        typing = TypingState(item: item.id, key: key(of: item.page), before: before, start: place)
    }

    /// Every letter is saved, but only the whole change can be undone.
    func typed(_ text: TypedText) {
        guard let typing, var item = item(typing.item) else { return }
        item.text = text
        let new = placed(item)
        changeIndex { index in
            if let place = index.items.firstIndex(where: { $0.id == new.id }) { index.items[place] = new }
        }
    }

    func endTyping() {
        guard let typing else { return }
        self.typing = nil
        guard let item = item(typing.item) else { return }
        // A box without words would be nothing to see and nothing to touch.
        if case .text(let text) = item.content, text.isEmpty { changeIndex { $0.items.removeAll { $0.id == item.id } } }
        if items(on: item.page) != typing.before { allowUndo(to: typing.before, on: typing.key) }
        contentChanged(on: item.page)
    }

    // MARK: Handwriting and type

    /// The handwriting in a loop.
    func writing(in piece: Piece) -> [PKStroke] { drawing(for: key(of: piece.page)).strokes(in: piece.rect.insetBy(dx: -6, dy: -6)) }

    /// Puts typed words on the page. Without `keeps` they take the place of
    /// the handwriting, which is kept in the item.
    @discardableResult
    func turnIntoType(_ text: TypedText, strokes: [PKStroke], colour: WordTint, on page: Int, keeps: Bool, isChosen: Bool = true) throws -> UUID? {
        let area = PKDrawing(strokes: strokes).bounds, paper = layout.paper(of: page), padding = PageItem.padding
        guard paper != .zero, !strokes.isEmpty else { return nil }
        var origin = CGPoint(x: area.minX - padding, y: area.minY - padding)
        let wanted = min(max(text.width, 40) + 2 * padding, paper.width * 0.9)
        if keeps {
            // Beside the writing if there is room, or else below it.
            if area.maxX + 20 + wanted <= paper.maxX { origin.x = area.maxX + 20 } else { origin.y = area.maxY + 8 }
        }
        origin.x = max(min(origin.x, paper.maxX - wanted), paper.minX)
        var item = PageItem(
            page: page, rect: CGRect(origin: origin, size: CGSize(width: wanted, height: 50)), content: .text(text), colour: colour.rawValue
        )
        let key = key(of: page), old = drawing(for: key)
        var ink = old
        if !keeps {
            let file = try folder.addItemFile(PKDrawing(strokes: strokes).dataRepresentation(), kind: "writing", type: "ink")
            let gone = Set(strokes.map(\.mark))
            ink = PKDrawing(strokes: old.strokes.filter { !gone.contains($0.mark) })
            item.writing = PageItem.Writing(file: file, origin: item.rect.origin)
        }
        item = placed(item)
        // It may have moved up at the end of the page.
        if item.writing != nil { item.writing?.origin = item.rect.origin }
        set(ink, items: items(on: page) + [item], on: key)
        if !keeps { melt?(key, PKDrawing(strokes: strokes)) }
        if isChosen { chosenItem = item.id }
        return item.id
    }

    /// Something was written beside words that are type already, and all of it
    /// was read again.
    /// - Parameters:
    ///   - writing: the ink of the words and what is new, as if they had been
    ///     written together.
    ///   - strokes: what is new, where it is on the page.
    func addToType(_ item: PageItem, _ text: TypedText, writing: [PKStroke], taking strokes: [PKStroke]) throws -> UUID? {
        guard let old = self.item(item.id), old.text == item.text else { return nil }
        let paper = layout.paper(of: old.page), key = key(of: old.page), ink = drawing(for: key), gone = Set(strokes.map(\.mark))
        let file = try folder.addItemFile(PKDrawing(strokes: writing).dataRepresentation(), kind: "writing", type: "ink")
        var new = old
        new.text = text
        new.rect.size.width = min(max(text.width, 40) + 2 * PageItem.padding, paper.width * 0.9)
        new = placed(new)
        new.writing = PageItem.Writing(file: file, origin: new.rect.origin)
        set(PKDrawing(strokes: ink.strokes.filter { !gone.contains($0.mark) }), items: items(on: old.page).map { $0.id == new.id ? new : $0 }, on: key)
        melt?(key, PKDrawing(strokes: strokes))
        return new.id
    }

    /// The ink that became these words, where they are now.
    func writing(of item: PageItem) -> PKDrawing? {
        guard let writing = item.writing, let data = try? Data(contentsOf: folder.url.appending(path: writing.file)),
              let drawing = try? PKDrawing(data: data) else { return nil }
        return drawing.transformed(using: CGAffineTransform(translationX: item.rect.minX - writing.origin.x, y: item.rect.minY - writing.origin.y))
    }

    /// Typed words that explain a piece. If the page ends there, it grows.
    @discardableResult
    func put(_ text: TypedText, below piece: Piece) -> PageItem? {
        guard (0..<pageCount).contains(piece.page), !text.isEmpty else { return nil }
        let paper = layout.paper(of: piece.page)
        guard paper != .zero else { return nil }
        let width = min(max(piece.rect.width, 420), paper.width * 0.9), left = max(min(piece.rect.minX, paper.maxX - width), paper.minX)
        let item = placed(PageItem(
            page: piece.page, rect: CGRect(x: left, y: piece.rect.maxY + 12, width: width, height: 50), content: .text(text),
            colour: WordTint.black.rawValue
        ))
        setItems(items(on: piece.page) + [item], on: key(of: piece.page))
        guard let saved = self.item(item.id) else { return nil }
        chosenItem = saved.id
        return saved
    }

    /// One tap, and the words are handwriting again, where they are now.
    func bringBackWriting(of item: PageItem) {
        guard self.item(item.id) == item, let writing = writing(of: item), !writing.strokes.isEmpty else { return }
        let key = key(of: item.page)
        if item.text != nil {
            changeIndex { index in
                var recent = index.restoredWriting ?? []
                recent.removeAll { $0.item.id == item.id }
                recent.append(RestoredWriting(item: item, page: key))
                index.restoredWriting = Array(recent.suffix(24))
            }
        }
        set(drawing(for: key).appending(writing), items: items(on: item.page).filter { $0.id != item.id }, on: key)
    }

    /// The selection is the complete, unchanged ink of a previous conversion.
    /// Keep the typed content the reader already checked, including formula files.
    func restoreTypedVersion(of strokes: [PKStroke], on page: Int) -> Bool {
        guard !strokes.isEmpty, (0..<pageCount).contains(page) else { return false }
        let key = key(of: page), marks = Set(strokes.map(\.mark))
        let all = drawing(for: key).strokes
        guard marks.count == strokes.count else { return false }
        let current = all.filter { marks.contains($0.mark) }
        guard current.count == strokes.count else { return false }
        let byMark = Dictionary(current.map { ($0.mark, $0) }, uniquingKeysWith: { first, _ in first })
        guard byMark.count == strokes.count else { return false }
        for previous in (index.restoredWriting ?? []).reversed() where previous.page == key {
            var item = previous.item
            guard self.item(item.id) == nil,
                  item.files.allSatisfy({ FileManager.default.fileExists(atPath: folder.url.appending(path: $0).path) }),
                  let original = writing(of: item)?.strokes, original.count == strokes.count,
                  Set(original.map(\.mark)) == marks,
                  original.allSatisfy({ old in byMark[old.mark].map { sameRestoredStroke(old, $0) } ?? false })
            else { continue }
            item.page = page
            stopChoosing()
            set(PKDrawing(strokes: all.filter { !marks.contains($0.mark) }), items: items(on: page) + [item], on: key)
            chosenItem = item.id
            return true
        }
        return false
    }

    private func sameRestoredStroke(_ original: PKStroke, _ current: PKStroke) -> Bool {
        guard original.ink.inkType == current.ink.inkType, original.ink.color == current.ink.color,
              original.maskedPathRanges == current.maskedPathRanges else { return false }
        return zip(original.path, current.path).allSatisfy { a, b in
            let first = a.location.applying(original.transform), second = b.location.applying(current.transform)
            return hypot(first.x - second.x, first.y - second.y) < 0.1
        }
    }

    /// The pencil touched typed words, or the eraser a typed formula: my own
    /// writing is on the paper again, and becomes type when the pen rests.
    /// - Parameter dot: what the touch left on the paper.
    /// - Returns: whether there is writing behind it.
    @discardableResult
    func reopen(_ item: PageItem, without dot: PKStroke? = nil) -> Bool {
        guard mode == .write, map == nil, let writing = writing(of: item), !writing.strokes.isEmpty else { return false }
        endTyping()
        stopChoosing()
        if liveType == nil { liveType = LiveType(model: self, turnsNew: false) }
        let key = key(of: item.page), ink = drawing(for: key), mark = dot?.mark
        let clean = mark == nil ? ink : PKDrawing(strokes: ink.strokes.filter { $0.mark != mark })
        set(clean.appending(writing), items: items(on: item.page).filter { $0.id != item.id }, on: key, before: clean)
        liveType?.open(item, writing)
        return true
    }

    /// What someone changed in their own writing is type again, in its place.
    /// - Parameter old: around the writing before.
    func close(_ item: PageItem, with text: TypedText, writing strokes: [PKStroke], before old: CGRect) throws -> UUID? {
        guard self.item(item.id) == nil, !strokes.isEmpty else { return nil }
        let paper = layout.paper(of: item.page), key = key(of: item.page), area = PKDrawing(strokes: strokes).bounds, gone = Set(strokes.map(\.mark))
        guard paper != .zero else { return nil }
        let file = try folder.addItemFile(PKDrawing(strokes: strokes).dataRepresentation(), kind: "writing", type: "ink")
        var new = item
        new.text = text
        new.rect.size.width = min(max(text.width, 40) + 2 * PageItem.padding, paper.width * 0.9)
        new.rect.origin = CGPoint(
            x: max(min(item.rect.minX + area.minX - old.minX, paper.maxX - new.rect.width), paper.minX), y: max(item.rect.minY + area.minY - old.minY, 0)
        )
        new = placed(new)
        new.writing = PageItem.Writing(file: file, origin: new.rect.origin)
        set(PKDrawing(strokes: drawing(for: key).strokes.filter { !gone.contains($0.mark) }), items: items(on: item.page) + [new], on: key)
        melt?(key, PKDrawing(strokes: strokes))
        return new.id
    }

    /// Ink and items change together, and one “Undo” takes back both.
    /// - Parameter before: what "Undo" brings back, when that is not the ink
    ///   as it is now.
    /// - Parameter scribble: the line that asked for it. It does not come back.
    /// - Parameter isStep: `false` when there is nothing to take back.
    func set(
        _ ink: PKDrawing, items new: [PageItem], on key: InkKey, before: PKDrawing? = nil, without scribble: PKStroke.Mark? = nil, isStep: Bool = true
    ) {
        guard let page = (0..<pageCount).first(where: { self.key(of: $0) == key }) else { return }
        let oldInk = (before ?? drawing(for: key)).without(scribble), oldItems = items(on: page)
        put(new, on: page)
        record(ink, for: key)
        showInk?(key, ink)
        if isStep {
            history?(key)?.registerUndo(withTarget: self) { model in
                MainActor.assumeIsolated { model.set(oldInk, items: oldItems, on: key, without: scribble) }
            }
        }
        liveType?.itemsChanged()
        contentChanged(on: page)
    }

    // MARK: Undo

    /// While someone types they take back the typing, not the last line of the
    /// pen.
    func undo() {
        LastSteps.note("undo")
        if typing != nil, let undoTyping { undoTyping(false) } else { tools.undo() }
    }
    func redo() {
        LastSteps.note("redo")
        if typing != nil, let undoTyping { undoTyping(true) } else { tools.redo() }
    }

    // MARK: Slides of pieces

    func source(of piece: Piece) -> PageItem.Source { source(page: piece.page, rect: piece.rect) }

    /// Pages of a notebook can have moved since then.
    func show(_ source: PageItem.Source) {
        if let found = index.derivations.first(where: { $0.id == source.derivation }) { return open(found) }
        if let map, let box = source.box, map.map[box] != nil { return map.choose(box) }
        let place = source.sheet.map(index.page) ?? source.page
        // A whole document has no place: a board or a map opens as it was left.
        show(page: min(place ?? source.page, max(pageCount - 1, 0)), rect: place == nil || source.rect.isEmpty ? nil : source.rect)
    }
}

/// An item whose words are being changed.
struct TypingState: Equatable {
    let id = UUID()
    var item: UUID
    var key: InkKey
    /// What was on the page before.
    var before: [PageItem]
    /// Where the cursor is at first.
    var start: TypedText.Place?
}

private extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat { Swift.min(Swift.max(self, range.lowerBound), range.upperBound) }
}

/// A picture as it is kept: not larger than a page needs.
struct ItemPicture {
    var data: Data
    /// In the coordinates of `PaperLayout`.
    var size: CGSize

    private static let longestSide: CGFloat = 2400

    /// Scanned paper comes as a PDF.
    private static func firstPage(of data: Data) -> UIImage? {
        guard let page = PDFDocument(data: data)?.page(at: 0) else { return nil }
        let size = page.shownSize
        guard size.width > 0, size.height > 0 else { return nil }
        let factor = longestSide / max(size.width, size.height)
        return page.thumbnail(of: CGSize(width: size.width * factor, height: size.height * factor), for: .cropBox)
    }

    static func made(from data: Data) -> ItemPicture? {
        guard let picture = UIImage(data: data) ?? firstPage(of: data), picture.size.width >= 1, picture.size.height >= 1 else { return nil }
        let whole = CGSize(width: picture.size.width * picture.scale, height: picture.size.height * picture.scale)
        let factor = min(1, longestSide / max(whole.width, whole.height))
        let bounds = CGRect(x: 0, y: 0, width: max(whole.width * factor, 1), height: max(whole.height * factor, 1))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        // On white: a JPEG has no see-through parts.
        let small = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            UIColor.white.setFill()
            context.fill(bounds)
            picture.draw(in: bounds)
        }
        guard let data = small.jpegData(compressionQuality: 0.85) else { return nil }
        return ItemPicture(data: data, size: CGSize(width: bounds.width / 2, height: bounds.height / 2))
    }
}
