//
//  MapBoxDrawing.swift
//  SubjectsFeature
//

import Handwriting
import PencilKit
import SwiftUI
import Theme
import UIKit

/// The colours of a map, on light paper and on that of the night.
struct MapInk: Hashable, Sendable {
    let isNight: Bool

    init(on paper: PaperTint = .white) { isNight = paper == .night }

    var paper: PaperTint { isNight ? .night : .white }
    /// Of a box.
    var ground: UIColor { (isNight ? PaperTint.nightBox : .white).color }
    var words: UIColor { paper.color(of: WordTint.black) }
    /// Numbers and small signs.
    var small: UIColor { paper.color(of: PaperInk.word) }
    var rule: UIColor { paper.color(of: PaperInk.line) }
    /// Lines between boxes are grey: they belong to no branch.
    var grey: UIColor { color(.gray) }

    func color(_ tint: FolderTint) -> UIColor { UIColor(tint.color(in: isNight ? .dark : .light)) }
    func line(_ tint: FolderTint) -> UIColor { color(tint).withAlphaComponent(0.7) }
}

/// What a box shows. Two that are equal look the same.
struct MapBoxLook: Hashable, Sendable {
    /// Its page stands below its name, and the others at its lower edge.
    struct Numbers: Hashable, Sendable {
        /// As it is called: "3" or "3a".
        var page: String?
        var cards = 0
        var lines = 0
        var known: MapKnown?

        var isEmpty: Bool { cards == 0 && lines == 0 }
    }

    /// The place for another map in it.
    enum Inside: Hashable, Sendable {
        case waiting
        case map(MapPreview)
        /// The lecture has none yet.
        case offer
    }

    var title: String
    var parts: [MapPart] = []
    var inside: Inside?
    var tint = FolderTint.blue
    var isMiddle = false
    /// Whether its content is in sight. `nil` when there is none.
    var isOpen: Bool?
    var numbers = Numbers()
    /// In a test, until it is opened: what stands on the cover.
    var cover: String?
    /// At least as large as this: someone drew it.
    var room: CGSize?
    /// As wide as that, also when its words would like more.
    var isSized = false
    /// Of its name. What is in it has its letters already.
    var letters = MapLetters()
    var ink = MapInk()
}

/// A box with the place of everything in it, in the coordinates of
/// `PaperLayout` from its own corner. The same on the screen, in a picture and
/// in a PDF.
struct MapBoxDrawing: Equatable, Sendable {
    let look: MapBoxLook
    let size: MapSize
    /// A box without a name has no bar for one: what is in it stands alone.
    let hasBar: Bool
    private let parts: [CGRect]
    /// Where the other map is, with a tap to go there.
    let inside: CGRect?
    /// The page that it is about, with a tap to go there.
    let page: CGRect?
    /// How high the bar with its name is, without the page. Zero without one.
    let name: CGFloat
    /// Where its content ends. Below that is room for more.
    let end: CGFloat
    /// How wide it has to be for what is in it.
    let needed: CGFloat
    /// Of its name, and of everything below it.
    private let nameSide: TextSide, partSide: TextSide

    static let usualWidth: CGFloat = usual
    private static let narrowest: CGFloat = 150, usual: CGFloat = 330, widest: CGFloat = 480
    /// The bar of a name, and what is a good place to touch without one.
    private static let bar: CGFloat = 44
    static let side: CGFloat = 14
    private static let gap: CGFloat = 10, foot: CGFloat = 30
    /// The line that opens a derivation.
    private static let line: CGFloat = 40
    /// Around a formula, on its strip.
    private static let room: CGFloat = 10
    private static let chip: CGFloat = 24
    /// A photo of a whole page must not hide the map.
    private static let tallest: CGFloat = 360
    static let corner: CGFloat = 14
    private static let coverCorner: CGFloat = 8
    /// By hand a box can be as narrow as this. Smaller letters of a formula
    /// could not be read.
    private static let tightest: CGFloat = 110, smallestFormula: CGFloat = 0.5
    /// A drawn box that is lower has room for one line: that is its name.
    private static let low: CGFloat = 80
    /// For what a new map is about.
    static let topicRoom = CGSize(width: 360, height: 120)
    /// The same with and without a map: nothing moves when it has been read.
    private static let insideSize = CGSize(width: 300, height: 170)

    /// - Parameter least: at least as wide as this, for boxes in a column.
    init(_ look: MapBoxLook, least: CGFloat = 0) {
        self.look = look
        let drawn = look.room ?? .zero, isSized = look.isSized && look.room != nil
        let wide = isSized ? max(drawn.width, Self.tightest) - 2 * Self.side : drawn.width - 2 * Self.side
        let most = isSized ? wide : max(Self.usual - 2 * Self.side, wide), widest = isSized ? wide : max(Self.widest - 2 * Self.side, wide)
        let opener = look.isMiddle ? 0 : Self.opener
        let isBare = look.parts.isEmpty && look.inside == nil
        hasBar = !look.title.isEmpty || (isBare && look.room == nil)
        // In a box with room for more it stays where someone goes on writing.
        let isAlone = isBare && look.isOpen == nil && look.numbers.page == nil && look.room == nil
        nameSide = look.letters.side ?? (isAlone ? .centre : .left)
        partSide = look.letters.side ?? .left
        let title = hasBar ? Self.title(look).size(within: most - opener) : .zero
        var width = title.width + (hasBar ? opener : 0)
        for part in look.parts {
            if let open = part.open {
                width = max(width, open.width)
                continue
            }
            switch part.content {
            case .words(let text): width = max(width, min(text.width, most))
            // A long formula in small letters could not be read.
            case .formula: width = max(width, min(part.size.width + 2 * Self.room, max(widest, part.size.width * Self.smallestFormula + 2 * Self.room)))
            case .writing: width = max(width, min(part.size.width, max(widest, part.size.width * Self.smallestFormula)))
            case .derivation: width = max(width, 220)
            case .picture: width = max(width, min(part.size.width * Self.fit(part), most))
            }
        }
        let foot = look.numbers
        if !foot.isEmpty { width = max(width, 96) }
        if look.inside != nil { width = max(width, Self.insideSize.width) }
        let shown = look.numbers.page.map { Self.words(page: $0).size().width + 34 }
        width = max(width, shown ?? 0)
        needed = width.rounded(.up) + 2 * Self.side
        width = max(width, max(least, look.room == nil ? Self.narrowest : MapPen.least.width) - 2 * Self.side, wide).rounded(.up)
        let usualName = max(title.height + 20, Self.bar)
        if !hasBar {
            name = 0
        } else if look.isMiddle {
            name = title.height + 34
        } else if isBare, drawn.height > 0, drawn.height < Self.low {
            name = max(usualName, drawn.height)
        } else {
            name = usualName
        }
        page = shown.map { [name] in CGRect(x: Self.side, y: name > 0 ? name - 6 : 10, width: $0.rounded(.up), height: Self.chip) }
        let head = page.map { $0.maxY + 10 } ?? name
        var top = head, parts: [CGRect] = []
        if !look.parts.isEmpty { top += Self.gap }
        for part in look.parts {
            var size = part.size
            if let open = part.open {
                size = CGSize(width: max(width, open.width), height: open.height)
            } else if case .words(let text) = part.content {
                size = CGSize(width: width, height: text.height(width: width))
            } else if part.derivation != nil {
                size = CGSize(width: width, height: Self.line)
            } else if case .formula = part.content {
                let factor = size.width > 0 ? min((width - 2 * Self.room) / size.width, 1) : 0
                size = CGSize(width: width, height: size.height * factor + 2 * Self.room)
            } else {
                let factor = size.width > 0 ? min(width / size.width, Self.fit(part)) : 0
                size = CGSize(width: size.width * factor, height: size.height * factor)
            }
            let left = part.open == nil ? max(width - size.width, 0) * partSide.share : 0
            parts.append(CGRect(x: Self.side + left, y: top, width: size.width, height: size.height))
            top += size.height + Self.gap
        }
        if look.inside != nil {
            if look.parts.isEmpty { top += Self.gap }
            inside = CGRect(x: Self.side, y: top, width: width, height: Self.insideSize.height)
            top += Self.insideSize.height + Self.gap
        } else {
            inside = nil
        }
        end = top
        if !foot.isEmpty { top += look.parts.isEmpty && look.inside == nil ? Self.foot + 4 : Self.foot - 4 }
        self.parts = parts
        let high = max(top, drawn.height, Self.bar).rounded(.up)
        // Without a name the lines of the map arrive at the middle.
        size = MapSize(size: CGSize(width: width + 2 * Self.side, height: high), head: hasBar ? head : high)
    }

    private static func fit(_ part: MapPart) -> CGFloat {
        guard case .picture = part.content, part.size.height > tallest else { return 1 }
        return tallest / part.size.height
    }

    var rect: CGRect { CGRect(origin: .zero, size: size.size) }

    private var hasBody: Bool { size.size.height > size.head }

    /// How far down writing can be its name: in the bar, or in a box that has
    /// room for nothing else.
    var nameRoom: CGFloat {
        if hasBar { return name }
        return look.parts.isEmpty && look.inside == nil && rect.height < Self.low ? rect.height : 0
    }

    /// Formulas and single lines of words, and where they are drawn.
    var oneLiners: [(part: MapPart, place: CGRect)] {
        zip(look.parts, parts).compactMap { part, place in
            guard look.cover == nil, part.open == nil else { return nil }
            switch part.content {
            case .formula where part.size.width > 0: return (part, formula(part, in: place))
            // A line that is broken looks different from how it was written.
            case .words(let text) where text.lines.count == 1 && text.width <= place.width:
                let width = text.width
                return (part, CGRect(x: place.minX + (place.width - width) * share(of: text.lines[0]), y: place.minY, width: width, height: place.height))
            default: return nil
            }
        }
    }

    /// Where a part is in the box.
    func place(of id: UUID) -> CGRect? { look.cover == nil ? zip(look.parts, parts).first { $0.0.id == id }?.1 : nil }

    /// What someone wrote, at a point of the box. Its own writing can come
    /// back.
    func written(at point: CGPoint) -> UUID? {
        guard look.cover == nil else { return nil }
        return zip(look.parts, parts).first { part, place in
            let area = if case .formula = part.content { formula(part, in: place) } else { place }
            return part.open == nil && part.handwriting != nil && area.insetBy(dx: -8, dy: -6).contains(point)
        }?.0.id
    }

    /// It begins at the left as a line of words does. When the box grows it
    /// stays where it is, and what someone writes beside it goes on there.
    private func formula(_ part: MapPart, in place: CGRect) -> CGRect {
        let room = Self.room, most = place.width - 2 * room
        let factor = part.size.width > 0 ? min(most / part.size.width, 1) : 0, width = part.size.width * factor
        return CGRect(x: place.minX + room + (most - width) * partSide.share, y: place.minY + room, width: width, height: part.size.height * factor)
    }

    /// The signs of a list stay at the left, and its words with them.
    private func share(of line: TypedText.Line) -> CGFloat { line.style.isList ? 0 : partSide.share }

    /// What the menu shows for the whole box.
    var shownSide: TextSide { hasBar ? nameSide : partSide }

    /// The end of the title bar shows what is in the box, or hides it.
    static let opener: CGFloat = 26

    /// Where a touch does that, larger than the arrow there.
    var openerRect: CGRect? {
        look.isOpen == nil || !hasBar ? nil : CGRect(x: rect.maxX - 52, y: 0, width: 52, height: name)
    }

    /// The derivation whose line is there.
    func derivation(at point: CGPoint) -> UUID? {
        zip(look.parts, parts).first { $0.derivation != nil && $1.insetBy(dx: -4, dy: -4).contains(point) }?.0.derivation?.id
    }

    /// The box without what someone crossed out in it: words, formulas,
    /// pictures. `nil` when all of it stays.
    /// - Parameter corner: of the box on the map.
    @MainActor
    func left(of box: MapBox, _ scribble: Scribble, corner: CGPoint) -> MapBox? {
        guard look.cover == nil else { return nil }
        var new = withoutName(box, corner) { scribble.words(of: $0, shownAs: $1, at: $2, width: $3) }
        for (part, place) in zip(look.parts, parts) {
            guard part.open == nil, let number = new.parts.firstIndex(where: { $0.id == part.id }) else { continue }
            let area = place.offsetBy(dx: corner.x, dy: corner.y)
            if case .words(let text) = part.content {
                guard let left = scribble.left(of: text.with(partSide), at: area.origin, width: area.width) else { continue }
                if left.isEmpty { new.parts.remove(at: number) } else { new.parts[number].content = .words(left) }
            } else if scribble.share(of: area) >= Scribble.enough {
                new.parts.remove(at: number)
            }
        }
        return new == box ? nil : new
    }

    /// - Parameter gone: which words of the name go, from how and where it is
    ///   shown.
    @MainActor
    private func withoutName(_ box: MapBox, _ corner: CGPoint, gone: (TypedText, NSAttributedString, CGPoint, CGFloat) -> Set<TypedText.Word>) -> MapBox {
        // A closed box without a name shows other words there.
        guard hasBar, !box.title.isEmpty, look.title == box.title else { return box }
        let place = namePlace, title = TypedText(plain: box.title)
        let gone = gone(title, Self.title(look, nameSide), CGPoint(x: corner.x + place.minX, y: corner.y + place.minY), place.width)
        var new = box
        if !gone.isEmpty { new.title = title.without(gone).plain }
        if new.title.isEmpty { new.written = nil }
        return new
    }

    /// The box without what the eraser touched in it. Of handwriting only the
    /// lines go that it touched, and the rest of them can be ink again. A typed
    /// formula is one thing: its own writing comes back first, so that the
    /// eraser can take a part of it.
    /// - Parameter corner: of the box on the map.
    @MainActor
    func left(of box: MapBox, _ rubber: Rubber, corner: CGPoint, in folder: WritingFolder) -> (box: MapBox, ink: [PKStroke], open: [UUID])? {
        guard look.cover == nil, rubber.bounds.intersects(rect.offsetBy(dx: corner.x, dy: corner.y)) else { return nil }
        var new = withoutName(box, corner) { rubber.words(of: $0, shownAs: $1, at: $2, width: $3) }, back: [PKStroke] = [], open: [UUID] = []
        for (part, place) in zip(look.parts, parts) {
            guard part.open == nil, let number = new.parts.firstIndex(where: { $0.id == part.id }) else { continue }
            let area = place.offsetBy(dx: corner.x, dy: corner.y)
            switch part.content {
            case .words(let text):
                if part.written != nil, rubber.words(of: text, shownAs: text.with(partSide).attributed(TypedLook(width: area.width)), at: area.origin, width: area.width)
                    .contains(where: text.isFormula) {
                    open.append(part.id)
                    continue
                }
                guard let left = rubber.left(of: text.with(partSide), at: area.origin, width: area.width) else { continue }
                if left.isEmpty { new.parts.remove(at: number) } else { new.parts[number].content = .words(left) }
            case .formula:
                guard rubber.touches(formula(part, in: area)) else { continue }
                if part.written != nil { open.append(part.id) } else { new.parts.remove(at: number) }
            case .writing:
                guard rubber.touches(area), let ink = handwriting(of: part.id, corner: corner, in: folder) else { continue }
                let left = ink.filter { stroke in !InkStroke.strokes(of: stroke).contains { rubber.touches($0.points) } }
                guard left.count < ink.count else { continue }
                if left.isEmpty {
                    new.parts.remove(at: number)
                } else if part.id == box.parts.last?.id {
                    new.parts.remove(at: number)
                    back = left
                } else if let file = try? MapWritten.file(left, in: folder) {
                    // Something stands below it and would come up under the ink.
                    new.parts[number].content = .writing(file: file)
                    new.parts[number].size = PKDrawing(strokes: left).bounds.size
                }
            // People draw on pictures, and a derivation is a lot of work.
            case .picture, .derivation: continue
            }
        }
        return new == box && open.isEmpty ? nil : (new, back, open)
    }

    /// The lines of a part that is still handwriting, where someone sees them.
    /// - Parameter corner: of the box on the map.
    func handwriting(of id: UUID, corner: CGPoint, in folder: WritingFolder) -> [PKStroke]? {
        guard look.cover == nil, let (part, place) = zip(look.parts, parts).first(where: { $0.0.id == id }), case .writing(let file) = part.content,
              let data = try? Data(contentsOf: folder.url.appending(path: file)), let ink = try? PKDrawing(data: data) else { return nil }
        let old = ink.bounds
        guard old.width > 0, old.height > 0 else { return nil }
        let size = CGAffineTransform(scaleX: place.width / old.width, y: place.height / old.height)
        let move = CGAffineTransform(translationX: -old.minX, y: -old.minY).concatenating(size)
            .concatenating(CGAffineTransform(translationX: corner.x + place.minX, y: corner.y + place.minY))
        return ink.transformed(using: move).strokes
    }

    /// The same box as large as someone wants it, and never too small for what
    /// is in it.
    func sized(to size: CGSize) -> MapBoxDrawing {
        var new = look
        new.room = CGSize(width: max(size.width, MapPen.least.width), height: max(size.height, MapPen.least.height))
        new.isSized = !look.title.isEmpty || !look.parts.isEmpty || look.inside != nil
        return MapBoxDrawing(new)
    }

    /// Where the name begins and where it ends. `nil` without one, or with a
    /// long one.
    var nameEnds: ClosedRange<CGFloat>? {
        let width = Self.title(look).size().width, place = namePlace
        guard !look.title.isEmpty, width <= rect.width - 2 * Self.side - Self.opener else { return nil }
        let left = place.minX + (place.width - width) * nameSide.share
        return left...(left + width)
    }

    /// Where the lines of the name are drawn. The end of the bar is for its
    /// arrow, and a name in the middle does not look pushed away by it.
    private var namePlace: CGRect {
        let free = look.isMiddle ? 0 : Self.opener, most = rect.width - 2 * Self.side - free
        let size = Self.title(look).size(within: most), hasArrow = look.isOpen != nil
        let left: CGFloat = switch nameSide {
        case .left: 0
        case .centre: !hasArrow || size.width + free <= most ? free / 2 : 0
        case .right: hasArrow ? 0 : free
        }
        return CGRect(x: Self.side + left, y: (name - size.height) / 2, width: most, height: size.height)
    }

    /// Beside the last line in it, where someone goes on writing.
    var beside: CGRect? {
        guard let part = look.parts.last, let place = parts.last, part.open == nil else { return nil }
        let left: CGFloat, height: CGFloat
        switch part.content {
        case .words(let text):
            guard let line = text.lines.last else { return nil }
            let last = TypedText(lines: [line], font: text.font, size: text.size), width = last.width
            // Nobody sees where a line ends that was too long.
            guard width < place.width - 20 else { return nil }
            (left, height) = (place.minX + (place.width - width) * share(of: line) + width, last.height(width: place.width))
        case .formula:
            left = formula(part, in: place).maxX
            height = place.height
        case .picture, .writing, .derivation: return nil
        }
        return CGRect(x: left, y: place.maxY - height, width: rect.width - left, height: height)
    }

    // MARK: Words

    static func font(_ look: MapBoxLook) -> UIFont {
        let size = (look.isMiddle ? 24 : 20) * look.letters.scale
        return look.letters.font.map { $0.font(size: size, isBold: true) } ?? .systemFont(ofSize: size, weight: .semibold)
    }

    private static func title(_ look: MapBoxLook, _ side: TextSide = .left) -> NSAttributedString {
        let words = look.title.isEmpty ? L("Empty Box") : look.title, black = look.ink.words
        let lines = NSMutableParagraphStyle()
        lines.alignment = side.alignment
        return NSAttributedString(string: words, attributes: [
            .font: font(look), .paragraphStyle: lines, .foregroundColor: look.title.isEmpty ? black.withAlphaComponent(0.45) : look.isMiddle ? UIColor.white : black,
        ])
    }

    private static func words(page: String, _ ink: MapInk = MapInk()) -> NSAttributedString {
        NSAttributedString(string: L("Page \(page)"), attributes: [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium), .foregroundColor: ink.words,
        ])
    }

    // MARK: Drawing

    /// Needs a current UIKit context with the corner of the box at zero.
    func draw(in context: CGContext, folder: URL?) {
        let ink = look.ink, isFilled = look.isMiddle && hasBar
        // White words stand on the middle one, so it is as strong as by day.
        let tint = isFilled ? MapInk().color(look.tint) : ink.color(look.tint), shape = UIBezierPath(roundedRect: rect, cornerRadius: Self.corner)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 1), blur: 5, color: UIColor.black.withAlphaComponent(0.2).cgColor)
        ink.ground.setFill()
        shape.fill()
        context.restoreGState()

        context.saveGState()
        shape.addClip()
        // Without a bar only a breath of its colour, so words stay easy to read.
        (isFilled ? tint : tint.withAlphaComponent(hasBar ? 0.17 : 0.05)).setFill()
        context.fill(CGRect(x: 0, y: 0, width: rect.width, height: hasBody ? size.head : rect.height))
        context.restoreGState()
        tint.withAlphaComponent(0.45).setStroke()
        shape.lineWidth = look.isMiddle ? 2 : 1
        shape.stroke()
        if look.isMiddle, !hasBar, look.parts.isEmpty, look.inside == nil {
            NSAttributedString(string: L("What is this map about?"), attributes: [
                .font: UIFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: ink.small,
            ]).draw(at: CGPoint(x: Self.side, y: 10))
        }

        if hasBar {
            Self.title(look, nameSide).draw(with: namePlace, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
        if hasBar, let isOpen = look.isOpen {
            draw(isOpen ? "chevron.up" : "chevron.down", at: CGPoint(x: rect.maxX - Self.side - 13, y: name / 2), ink.small)
        }
        if let page, let number = look.numbers.page {
            ink.ground.withAlphaComponent(0.85).setFill()
            UIBezierPath(roundedRect: page, cornerRadius: page.height / 2).fill()
            let left = page.minX + 9 + draw("doc.text", at: CGPoint(x: page.minX + 9, y: page.midY), ink.small) + 5
            let words = Self.words(page: number, ink)
            words.draw(at: CGPoint(x: left, y: page.midY - words.size().height / 2))
        }
        if let cover = look.cover { draw(cover: cover) } else {
            for (part, place) in zip(look.parts, parts) { draw(part, in: place, context, folder) }
        }
        if let inside { drawInside(in: inside, context) }
        if !look.numbers.isEmpty { drawNumbers() }
    }

    private func drawInside(in place: CGRect, _ context: CGContext) {
        look.ink.rule.withAlphaComponent(0.25).setFill()
        UIBezierPath(roundedRect: place, cornerRadius: Self.coverCorner).fill()
        switch look.inside {
        case .map(let preview): draw(preview, in: place.insetBy(dx: 10, dy: 10), context)
        case .offer: draw(words: L("Make a Map"), in: place)
        case .waiting, nil: break
        }
    }

    private func draw(_ preview: MapPreview, in place: CGRect, _ context: CGContext) {
        guard preview.count > 0 else { return draw(words: L("Empty Map"), in: place) }
        guard preview.area.width > 0, preview.area.height > 0 else { return }
        let scale = min(place.width / preview.area.width, place.height / preview.area.height, 0.5)
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: place.midX, y: place.midY)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -preview.area.midX, y: -preview.area.midY)
        context.setLineWidth(1.2 / scale)
        for branch in preview.branches {
            context.addLines(between: branch.points)
            context.setStrokeColor(look.ink.line(branch.tint).cgColor)
            context.strokePath()
        }
        for shape in preview.shapes {
            let tint = look.ink.color(shape.tint), path = UIBezierPath(roundedRect: shape.rect, cornerRadius: Self.corner)
            (shape.isMiddle ? tint : look.ink.ground).setFill()
            path.fill()
            guard !shape.isMiddle else { continue }
            tint.withAlphaComponent(0.25).setFill()
            path.fill()
        }
    }

    private func draw(words: String, in place: CGRect) {
        let words = NSAttributedString(string: words, attributes: [
            .font: UIFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: look.ink.color(.blue),
        ])
        let size = words.size()
        words.draw(at: CGPoint(x: place.midX - size.width / 2, y: place.midY - size.height / 2))
    }

    private func draw(_ part: MapPart, in place: CGRect, _ context: CGContext, _ folder: URL?) {
        let item: PageItem
        guard part.open == nil else {
            // The writing itself is ink on the paper. This says that it is one
            // thing, and still in the box.
            look.ink.color(look.tint).withAlphaComponent(0.12).setFill()
            UIBezierPath(roundedRect: place.insetBy(dx: -6, dy: -4), cornerRadius: Self.coverCorner).fill()
            return
        }
        switch part.content {
        case .words(let text):
            item = PageItem(page: 0, rect: place.insetBy(dx: -PageItem.padding, dy: -PageItem.padding), content: .text(text.with(partSide)))
        case .formula(let tex, let file):
            // On a strip of its own, where the eye finds it first.
            look.ink.color(look.tint).withAlphaComponent(0.07).setFill()
            UIBezierPath(roundedRect: place, cornerRadius: Self.coverCorner).fill()
            item = PageItem(page: 0, rect: formula(part, in: place), content: .formula(tex: tex, file: file))
        // The number of its page stands below.
        case .picture(let file, _): item = PageItem(page: 0, rect: place, content: .picture(file: file, source: nil))
        case .writing(let file):
            guard let folder else { return }
            let pixels: CGFloat = abs(context.ctm.a) > 2.5 ? 4 : 2
            WritingPictures.shared.picture(at: folder.appending(path: file), pixels: pixels, isDark: look.ink.isNight)?.draw(in: place)
            return
        case .derivation:
            if let derivation = part.derivation { draw(derivation, pages: MapDerivation.pages(of: part.size), in: place) }
            return
        }
        ItemArtist(item: item, folder: folder, paper: look.ink.paper).draw(in: context)
    }

    private func draw(_ derivation: MapDerivation, pages: Int, in place: CGRect) {
        let tint = look.ink.color(SidePageKind.of(derivation.kind).tint)
        tint.withAlphaComponent(0.12).setFill()
        UIBezierPath(roundedRect: place, cornerRadius: Self.coverCorner).fill()
        let black = look.ink.words, grey = look.ink.small
        let left = place.minX + 10 + draw("scroll", at: CGPoint(x: place.minX + 10, y: place.midY), tint) + 8
        draw("chevron.right", at: CGPoint(x: place.maxX - 18, y: place.midY), grey)
        let words = NSMutableAttributedString(string: derivation.shownTitle, attributes: [
            .font: UIFont.systemFont(ofSize: 16, weight: .medium), .foregroundColor: black,
        ])
        if pages > 1 {
            words.append(NSAttributedString(string: "  " + L("\(pages) pages"), attributes: [.font: UIFont.systemFont(ofSize: 14), .foregroundColor: grey]))
        }
        let high = words.size().height
        words.draw(
            with: CGRect(x: left, y: place.midY - high / 2, width: max(place.maxX - 24 - left, 0), height: high),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil
        )
    }

    private func draw(cover: String) {
        guard let first = parts.first, let last = parts.last else { return }
        let area = CGRect(x: Self.side / 2, y: first.minY - 3, width: rect.width - Self.side, height: last.maxY - first.minY + 6)
        PaperTint.yellowNote.color.setFill()
        UIBezierPath(roundedRect: area, cornerRadius: Self.coverCorner).fill()
        let words = NSAttributedString(string: cover, attributes: [
            .font: UIFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: PaperTint.yellowNote.color(of: WordTint.black),
        ])
        let size = words.size(), wide = min(size.width, area.width - 12)
        words.draw(
            with: CGRect(x: area.midX - wide / 2, y: area.midY - size.height / 2, width: wide, height: size.height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil
        )
    }

    private func drawNumbers() {
        let numbers = look.numbers, middle = rect.maxY - Self.foot / 2 - 1
        var left = Self.side
        let grey = look.ink.small
        for (symbol, number) in [("rectangle.stack", numbers.cards), ("link", numbers.lines)] where number > 0 {
            left += draw(symbol, at: CGPoint(x: left, y: middle), grey) + 4
            let words = NSAttributedString(string: number.formatted(), attributes: [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium), .foregroundColor: grey,
            ])
            let size = words.size()
            words.draw(at: CGPoint(x: left, y: middle - size.height / 2))
            left += size.width + 12
        }
        if let known = numbers.known { draw(known.symbol, at: CGPoint(x: rect.maxX - Self.side - 16, y: middle), known.color) }
    }

    /// Returns how wide it is.
    @discardableResult
    private func draw(_ symbol: String, at place: CGPoint, _ color: UIColor) -> CGFloat {
        let look = UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        guard let picture = UIImage(systemName: symbol, withConfiguration: look)?.withTintColor(color, renderingMode: .alwaysOriginal) else { return 0 }
        picture.draw(at: CGPoint(x: place.x, y: place.y - picture.size.height / 2))
        return picture.size.width
    }

    /// For VoiceOver.
    var spoken: String {
        let inside = look.cover != nil ? [L("Covered")] : look.parts.map(\.words).filter { !$0.isEmpty }
        let map = if case .map(let preview) = look.inside { [L("Map with \(preview.count) boxes")] } else { [String]() }
        let page = look.numbers.page.map { [L("Page \($0)")] } ?? []
        let name = look.title.isEmpty ? inside.isEmpty && map.isEmpty ? [L("Empty Box")] : [] : [look.title]
        return (name + page + inside + map).joined(separator: ", ")
    }
}

extension MapKnown {
    /// A picture and not only a colour.
    var symbol: String {
        switch self {
        case .missed: "xmark.circle.fill"
        case .learning: "circle.lefthalf.filled"
        case .safe: "checkmark.circle.fill"
        case .new: "circle.dashed"
        }
    }

    var tint: FolderTint {
        switch self {
        case .missed: .red
        case .learning: .orange
        case .safe: .green
        case .new: .gray
        }
    }

    var color: UIColor { UIColor(tint.color(in: .light)) }

    var label: String {
        switch self {
        case .missed: L("Often Missed")
        case .learning: L("Learning")
        case .safe: L("Safe")
        case .new: L("Not Started")
        }
    }
}

private extension NSAttributedString {
    func size(within width: CGFloat) -> CGSize {
        let size = boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        ).size
        return CGSize(width: size.width.rounded(.up) + 1, height: size.height.rounded(.up))
    }
}

/// Handwriting in boxes. It is drawn many times, and a file never changes.
final class WritingPictures: Sendable {
    static let shared = WritingPictures()

    /// Safe to use from every thread.
    private nonisolated(unsafe) let pictures = NSCache<NSString, UIImage>()

    private init() { pictures.totalCostLimit = 40_000_000 }

    /// - Parameter isDark: of the paper. Black ink is white there.
    func picture(at url: URL, pixels: CGFloat, isDark: Bool = false) -> UIImage? {
        let name = "\(url.path)|\(pixels)|\(isDark)" as NSString
        if let picture = pictures.object(forKey: name) { return picture }
        guard let data = try? Data(contentsOf: url), let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return nil }
        let picture = drawing.picture(of: drawing.bounds, scale: pixels, isDark: isDark)
        pictures.setObject(picture, forKey: name, cost: Int(picture.size.width * picture.size.height * pixels * pixels) * 4)
        return picture
    }
}
