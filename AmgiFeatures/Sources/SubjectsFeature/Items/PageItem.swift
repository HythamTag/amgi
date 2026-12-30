//
//  PageItem.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation

/// Something that was put on a page: typed words, a sticky note, a formula or
/// a picture. It lies below the ink, so people can write on it.
struct PageItem: Codable, Identifiable, Hashable, Sendable {
    enum Content: Codable, Hashable, Sendable {
        case text(TypedText)
        case note(TypedText)
        /// `file` is the formula as it is drawn, a PDF.
        case formula(tex: String, file: String)
        case picture(file: String, source: Source?)
    }

    /// The slide that a picture is a piece of.
    struct Source: Codable, Hashable, Sendable {
        /// As `Subject.id` and `SubjectFile.id`.
        var subject: String
        var file: String
        var name: String
        /// Counted from zero.
        var page: Int
        /// The page itself, when it is one of a notebook or an own one in a PDF.
        var sheet: UUID?
        var rect: CGRect
        /// Stays the same when the document gets another name.
        var document: UUID?
        /// On a map: the box, wherever it lies now.
        var box: UUID?
        /// Its paper beside the page is open then.
        var derivation: UUID?
        /// "3a" for an own page in a PDF, as it was called then.
        var label: String?
        /// The printed page in front of an own one.
        var behind: Int?

        var pageName: String { label ?? "\(page + 1)" }
        /// Where it is among the printed pages.
        var slide: Int { behind ?? page }
    }

    /// The handwriting that became these words. One tap brings it back.
    struct Writing: Codable, Hashable, Sendable {
        /// Its lines, in the coordinates of the page.
        var file: String
        /// Where the item lay when they became words.
        var origin: CGPoint
    }

    let id: UUID
    /// Counted from zero.
    var page: Int
    /// In the coordinates of `PaperLayout`.
    var rect: CGRect
    var content: Content
    /// `RRGGBB`: of the words, or of a sticky note itself.
    var colour: String?
    var writing: Writing?

    init(id: UUID = UUID(), page: Int, rect: CGRect, content: Content, colour: String? = nil, writing: Writing? = nil) {
        self.id = id
        self.page = page
        self.rect = rect
        self.content = content
        self.colour = colour
        self.writing = writing
    }

    static let smallest: CGFloat = 40
    static let textWidth: CGFloat = 460
    static let noteSide: CGFloat = 240
    /// Below a piece of a slide stands where it is from.
    static let captionHeight: CGFloat = 26

    var text: TypedText? {
        get {
            switch content {
            case .text(let text), .note(let text): text
            case .formula, .picture: nil
            }
        }
        set {
            guard let newValue else { return }
            switch content {
            case .text: content = .text(newValue)
            case .note: content = .note(newValue)
            case .formula, .picture: break
            }
        }
    }

    /// What it shows from the folder of the document.
    var files: [String] {
        let shown = switch content {
        case .text(let text), .note(let text): text.formulas.map(\.file)
        case .formula(_, let file), .picture(let file, _): [file]
        }
        return shown + (writing.map { [$0.file] } ?? [])
    }

    var source: Source? { if case .picture(_, let source) = content { source } else { nil } }

    /// Everything it needs on the page, with the line below a piece.
    var shownRect: CGRect {
        guard source != nil else { return rect }
        return CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height + Self.captionHeight)
    }

    /// It looks right only in one shape.
    var hasShape: Bool {
        switch content {
        case .text, .note: false
        case .formula, .picture: true
        }
    }

    /// A corner keeps the shape of a picture, and typed words are as high as
    /// their letters. A sticky note is paper: it takes every size.
    private func growsAsOne(from point: SizePoint) -> Bool {
        switch content {
        case .note: false
        case .text: point.y != 0
        case .formula, .picture: point.isCorner
        }
    }

    // MARK: Moving

    /// On the page, whatever someone does.
    static func inside(_ rect: CGRect, of page: CGRect) -> CGRect {
        CGRect(
            x: min(max(rect.minX, page.minX), max(page.maxX - rect.width, page.minX)),
            y: min(max(rect.minY, page.minY), max(page.maxY - rect.height, page.minY)),
            width: rect.width, height: rect.height
        )
    }

    func moved(by move: CGSize, on page: CGRect) -> PageItem {
        var new = self
        new.rect = Self.inside(rect.offsetBy(dx: move.width, dy: move.height), of: page)
        return new
    }

    /// At one of the points around it. The other side stays where it is.
    func resized(from point: SizePoint, by move: CGSize, on page: CGRect) -> PageItem {
        guard rect.width > 0, rect.height > 0 else { return self }
        let wanted = CGSize(width: rect.width + point.x * move.width, height: rect.height + point.y * move.height)
        let room = CGSize(
            width: point.x < 0 ? rect.maxX - page.minX : page.maxX - rect.minX,
            height: point.y < 0 ? rect.maxY - page.minY : page.maxY - rect.minY
        )
        var new = self
        if growsAsOne(from: point) {
            // The larger of both ways counts, so that it follows the finger.
            let wide = wanted.width / rect.width, high = wanted.height / rect.height
            new = grown(by: point.x == 0 ? high : point.y == 0 ? wide : max(wide, high), within: room)
        } else {
            let least = CGSize(width: min(hasShape ? Self.smallest : Self.smallest * 2, rect.width), height: min(Self.smallest, rect.height))
            if point.x != 0 { new.rect.size.width = max(min(wanted.width, room.width), least.width) }
            if point.y != 0 { new.rect.size.height = max(min(wanted.height, room.height), least.height) }
        }
        // Words can need another height than the finger wants.
        new = new.fitted()
        new.rect.origin = CGPoint(
            x: point.x < 0 ? rect.maxX - new.rect.width : rect.minX,
            y: point.y < 0 ? max(rect.maxY - new.rect.height, page.minY) : rect.minY
        )
        return new
    }

    /// Between two fingers that lie across: all of it becomes larger or
    /// smaller, with its letters.
    /// - Parameter move: of its middle.
    func scaled(by factor: CGFloat, moved move: CGSize = .zero, on page: CGRect) -> PageItem {
        grown(by: factor, within: page.size).around(rect, moved: move, on: page)
    }

    /// Between two fingers beside each other or one above the other.
    /// - Parameter more: how much further apart they are now.
    func stretched(_ way: PinchWay, by more: CGFloat, moved move: CGSize = .zero, on page: CGRect) -> PageItem {
        // As wide or as high as the page, wherever it is on it.
        let room = CGRect(origin: rect.origin, size: page.size)
        let new = resized(from: way == .wide ? .right : .bottom, by: CGSize(width: more, height: more), on: room)
        return new.around(rect, moved: move, on: page)
    }

    /// With its middle where that of another place is.
    private func around(_ old: CGRect, moved move: CGSize, on page: CGRect) -> PageItem {
        var new = self
        new.rect.origin = CGPoint(x: old.midX + move.width - rect.width / 2, y: old.midY + move.height - rect.height / 2)
        new.rect = Self.inside(new.rect, of: page)
        return new
    }

    private func grown(by factor: CGFloat, within room: CGSize) -> PageItem {
        guard rect.width > 0, rect.height > 0 else { return self }
        var least = min(Self.smallest / max(rect.width, rect.height), 1), most = min(room.width / rect.width, room.height / rect.height)
        if let size = text?.size, size > 0 {
            least = max(least, Self.letters.lowerBound / size)
            most = min(most, Self.letters.upperBound / size)
        }
        let factor = min(max(factor, least), max(most, least))
        var new = self
        new.rect.size = CGSize(width: rect.width * factor, height: rect.height * factor)
        guard let text else { return new }
        new.text?.size = text.size * factor
        guard case .text = content, let words = new.text else { return new }
        // The empty edge stays as it is, so that the lines break where they did.
        var width = wordsWidth * factor
        if text.width <= wordsWidth { width = max(width, words.width) }
        new.rect.size.width = width + 2 * Self.padding
        return new.fitted()
    }

    /// No larger than what is in it: words without empty room beside them, and
    /// a picture in its own shape again.
    /// - Parameter own: how large the picture or the formula is in its file.
    func fittedToContent(_ own: CGSize?) -> PageItem {
        var new = self
        if let text {
            new.rect.size = CGSize(width: max(min(text.width, wordsWidth) + 2 * Self.padding, min(Self.smallest * 2, rect.width)), height: 0)
            return new.fitted()
        }
        guard let own, own.width > 0, own.height > 0 else { return self }
        new.rect.size.height = rect.width * own.height / own.width
        return new
    }

    /// Smaller ones could not be read, and larger ones fill the screen.
    static let letters: ClosedRange<Double> = 8...120

    /// A picture or formula with this size at a point: not larger than it is,
    /// and never wider than most of the page.
    static func rect(for size: CGSize, around center: CGPoint, on page: CGRect, widest: CGFloat = 0.6) -> CGRect {
        guard size.width > 0, size.height > 0 else { return CGRect(origin: center, size: .zero) }
        // A board is large, but a picture on it should not be.
        let sheet = CGSize(width: min(page.width, PaperLayout.pageWidth), height: min(page.height, NotebookPage.sheetHeight))
        let factor = min(1, sheet.width * widest / size.width, sheet.height * 0.8 / size.height)
        let shown = CGSize(width: size.width * factor, height: size.height * factor)
        return inside(
            CGRect(x: center.x - shown.width / 2, y: center.y - shown.height / 2, width: shown.width, height: shown.height),
            of: page
        )
    }
}

/// Things that lie on a page with a certain number.
protocol OnPage {
    var page: Int { get set }
}

extension PageItem: OnPage {}
extension Cover: OnPage {}
extension Derivation: OnPage {}

extension Array where Element: OnPage {
    /// `new` gives each page its new number, or `nil` when it is gone.
    func renumbered(_ new: (Int) -> Int?) -> [Element] {
        compactMap { old in
            new(old.page).map { page in
                var moved = old
                moved.page = page
                return moved
            }
        }
    }
}

/// A list that leaves out what it can't read, instead of failing as a whole.
struct Readable<Element: Decodable>: Decodable {
    private struct One: Decodable {
        let value: Element?
        init(from decoder: any Decoder) throws { value = try? Element(from: decoder) }
    }

    let elements: [Element]

    init(from decoder: any Decoder) throws {
        elements = try [One](from: decoder).compactMap(\.value)
    }
}
