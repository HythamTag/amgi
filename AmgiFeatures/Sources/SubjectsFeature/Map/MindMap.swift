//
//  MindMap.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting
import Theme

/// A mind map: one box in the middle, all others below another one, and lines
/// between any two. Where a box lies is not kept here: `MapPlan` finds it.
struct MindMap: Hashable, Sendable {
    /// Those of one parent stand in their order. There is always the middle.
    private(set) var boxes: [MapBox]
    var lines: [MapLine] = []
    /// Of all branches that have none of their own.
    var shape = MapShape.right
    /// The centre of the middle box on the paper.
    var center: CGPoint
    /// Off when every box stays where someone put it.
    var isTidy = true
    var look = MapLook()
    /// The document it belongs to, such as the slides of a lecture.
    var about: PageItem.Source?
    /// Every lecture of the folder has a box, with the map of the lecture in it.
    var isOfFolder = false
    /// The name of the file as long as nobody gave it one. Then it takes that
    /// of the middle box.
    var usualName: String?

    init(title: String, center: CGPoint) {
        boxes = [MapBox(title: title)]
        self.center = center
    }

    /// In the middle of a free page.
    init(title: String, on board: Notebook) {
        let page = board.pages.first?.size ?? .zero
        self.init(title: title, center: CGPoint(x: page.width / 2, y: page.height / 2))
    }

    /// Only for changes that keep the tree whole.
    mutating func setBoxes(_ new: [MapBox]) { boxes = Self.repaired(new) }

    /// One middle, no box twice, and none that nobody could reach.
    static func repaired(_ boxes: [MapBox]) -> [MapBox] {
        var seen: Set<UUID> = []
        var all = boxes.filter { seen.insert($0.id).inserted }
        if all.isEmpty { all = [MapBox(title: "")] }
        let middle = all.firstIndex { $0.parent == nil } ?? 0
        all.insert(all.remove(at: middle), at: 0)
        all[0].parent = nil
        all[0].isFolded = false
        var parents = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0.parent) })
        for number in all.indices.dropFirst() {
            var way: Set<UUID> = [all[number].id], next = all[number].parent
            while let id = next, id != all[0].id {
                guard let further = parents[id], way.insert(id).inserted else {
                    next = nil
                    break
                }
                next = further
            }
            guard next == nil else { continue }
            all[number].parent = all[0].id
            parents[all[number].id] = all[0].id
        }
        return all
    }
}

struct MapBox: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    /// `nil` for the middle.
    var parent: UUID?
    var title: String
    /// What is in it, from top to bottom.
    var parts: [MapPart] = []
    /// `FolderTint`. Without one it has the colour of its parent.
    var colourName: String?
    /// Everything below it is out of sight.
    var isFolded = false
    /// Whether only its name is in sight. `nil` as in the rest of the map.
    var isClosed: Bool?
    /// A frame around it and everything below it.
    var isFramed = false
    /// Of everything below it, when that is not as in the rest of the map.
    var shape: MapShape?
    /// Its centre, seen from the centre of the middle box. Only when the map
    /// does not tidy up by itself.
    var place: CGPoint?
    /// As large as someone drew it, or larger when more is in it.
    var room: CGSize?
    /// Someone made it this large, so it stays so on every map.
    var isSized: Bool?
    /// Someone drew it, and no line leads to it yet.
    var isLoose: Bool?
    /// What the line that leads to it says, such as "causes".
    var lineWords: String?
    /// Its name as it was written by hand.
    var written: String?
    /// Someone took its writing back, so it does not turn into type by itself.
    var staysWritten: Bool?
    /// Someone wants all of it as handwriting, also what they write later.
    var keepsWriting: Bool?
    /// Its letters. `nil` as in the rest of the map.
    var letters: MapLetters?
    /// The slide it is about.
    var slide: PageItem.Source?
    /// The notes of its cards in Anki.
    var cards: [Int64] = []
    /// Another map that it holds.
    var inside: PageItem.Source?
    /// What is written beside it, while it is out of sight.
    var tucked: Tucked?

    /// In coordinates from the corner of the box.
    struct Tucked: Codable, Hashable, Sendable {
        var ink: String?
        var items: [PageItem] = []
        var covers: [Cover] = []
    }

    init(id: UUID = UUID(), parent: UUID? = nil, title: String, parts: [MapPart] = [], colourName: String? = nil) {
        self.id = id
        self.parent = parent
        self.title = title
        self.parts = parts
        self.colourName = colourName
    }

    /// Nothing is in it.
    var isBare: Bool { title.isEmpty && parts.isEmpty && cards.isEmpty && slide == nil && inside == nil }

    /// What it shows from the folder of the map.
    var files: [String] {
        let ink = [written, tucked?.ink].compactMap(\.self), items = tucked?.items ?? []
        return parts.flatMap(\.files) + ink + items.flatMap(\.files)
    }
}

/// Something in a box.
struct MapPart: Codable, Identifiable, Hashable, Sendable {
    enum Content: Codable, Hashable, Sendable {
        case words(TypedText)
        /// `file` is the formula as it is drawn, a PDF.
        case formula(tex: String, file: String)
        case picture(file: String, source: PageItem.Source?)
        /// My handwriting: `file` holds its lines.
        case writing(file: String)
        /// Too long for a box: `InkKey.derivation` holds its lines, or the
        /// document of `source`.
        case derivation(id: UUID, title: String, source: PageItem.Source?)
    }

    let id: UUID
    var content: Content
    /// As large as it is by itself. Words have none, and a derivation is only
    /// as long as it was last.
    var size: CGSize
    /// The handwriting that it was made from.
    var written: String?
    /// While that handwriting is on the paper, so that someone can change it:
    /// how much room it takes.
    var open: CGSize?
    /// How much larger than usual a formula is. That is in `size` already.
    var scale: Double?
    /// It is the name of the box as it was written.
    var isName: Bool?
    /// `SidePageKind` of a side page.
    var kind: String?

    init(id: UUID = UUID(), _ content: Content, size: CGSize = .zero, written: String? = nil) {
        self.id = id
        self.content = content
        self.size = size
        self.written = written
    }

    var files: [String] { shownFiles + [written].compactMap(\.self) }

    private var shownFiles: [String] {
        switch content {
        case .words(let text): text.formulas.map(\.file)
        case .formula(_, let file), .picture(let file, _), .writing(let file): [file]
        case .derivation(let id, _, let source): source == nil ? [InkKey.derivation(id).fileName] : []
        }
    }

    /// For search and for people who listen.
    var words: String {
        switch content {
        case .words(let text): text.plain
        case .formula(let tex, _): tex
        case .picture(_, let source): source.map(\.name) ?? ""
        case .writing: ""
        case .derivation(_, let title, _): title.isEmpty ? SidePageKind.of(kind).name : title
        }
    }
}

/// Which letters the words in a box have, how large everything typed is, and
/// to which side everything in it goes.
struct MapLetters: Codable, Hashable, Sendable {
    /// `nil` for the usual ones.
    var font: Letters?
    var scale = 1.0
    /// `nil` as it fits the box: a name alone goes to the middle.
    var side: TextSide?

    init(font: Letters? = nil, scale: Double = 1, side: TextSide? = nil) {
        self.font = font
        self.scale = scale
        self.side = side
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        font = try? values.decode(Letters.self, forKey: .font)
        scale = (try? values.decode(Double.self, forKey: .scale)) ?? 1
        side = try? values.decode(TextSide.self, forKey: .side)
    }
}

/// A line between two boxes that are not parent and child.
struct MapLine: Codable, Identifiable, Hashable, Sendable {
    enum Arrow: String, Codable, CaseIterable, Sendable { case none, oneWay, bothWays }

    let id: UUID
    var from: UUID
    var to: UUID
    /// Such as "leads to".
    var words = ""
    var arrow = Arrow.oneWay

    init(id: UUID = UUID(), from: UUID, to: UUID, words: String = "", arrow: Arrow = .oneWay) {
        self.id = id
        self.from = from
        self.to = to
        self.words = words
        self.arrow = arrow
    }
}

/// How the boxes below another one stand.
enum MapShape: String, Codable, CaseIterable, Identifiable, Sendable {
    case right, bothSides, down, list, timeLine, frame, table, star

    var id: String { rawValue }

    /// These two are all around a box, so there is no room for its parent.
    var isOnlyForTheMiddle: Bool { self == .bothSides || self == .star }
}

/// What a map shows, and what its colours mean.
struct MapLook: Codable, Hashable, Sendable {
    enum Colours: String, Codable, CaseIterable, Sendable { case mine, known }

    var showsLines = true
    var showsNumbers = true
    var onlyTitles = false
    var colours = Colours.mine
    /// Of all boxes that have none of their own.
    var letters: MapLetters?

    init() {}

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        showsLines = (try? values.decode(Bool.self, forKey: .showsLines)) ?? true
        showsNumbers = (try? values.decode(Bool.self, forKey: .showsNumbers)) ?? true
        onlyTitles = (try? values.decode(Bool.self, forKey: .onlyTitles)) ?? false
        colours = (try? values.decode(Colours.self, forKey: .colours)) ?? .mine
        letters = try? values.decode(MapLetters.self, forKey: .letters)
    }
}

// MARK: Files

/// A file of a newer version can have things that this one does not know. Only
/// they are left out.
extension MindMap: Codable {
    private enum CodingKeys: String, CodingKey { case boxes, lines, shape, center, isTidy, look, about, isOfFolder, usualName }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        boxes = Self.repaired(try values.decode(Readable<MapBox>.self, forKey: .boxes).elements)
        center = try values.decode(CGPoint.self, forKey: .center)
        lines = (try? values.decode(Readable<MapLine>.self, forKey: .lines).elements) ?? []
        shape = (try? values.decode(MapShape.self, forKey: .shape)) ?? .right
        isTidy = (try? values.decode(Bool.self, forKey: .isTidy)) ?? true
        look = (try? values.decode(MapLook.self, forKey: .look)) ?? MapLook()
        about = try? values.decode(PageItem.Source.self, forKey: .about)
        isOfFolder = (try? values.decode(Bool.self, forKey: .isOfFolder)) ?? false
        usualName = try? values.decode(String.self, forKey: .usualName)
        let ids = Set(boxes.map(\.id))
        lines.removeAll { !ids.contains($0.from) || !ids.contains($0.to) || $0.from == $0.to }
    }
}

extension MapBox {
    private enum CodingKeys: String, CodingKey {
        case id, parent, title, parts, colourName, isFolded, isClosed, isFramed, shape, place, room, isSized, isLoose, lineWords, written, staysWritten, keepsWriting, letters, slide, cards,
             inside, tucked
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        parent = try? values.decode(UUID.self, forKey: .parent)
        parts = (try? values.decode(Readable<MapPart>.self, forKey: .parts).elements) ?? []
        colourName = try? values.decode(String.self, forKey: .colourName)
        isFolded = (try? values.decode(Bool.self, forKey: .isFolded)) ?? false
        isClosed = try? values.decode(Bool.self, forKey: .isClosed)
        isFramed = (try? values.decode(Bool.self, forKey: .isFramed)) ?? false
        shape = try? values.decode(MapShape.self, forKey: .shape)
        place = try? values.decode(CGPoint.self, forKey: .place)
        room = try? values.decode(CGSize.self, forKey: .room)
        isSized = try? values.decode(Bool.self, forKey: .isSized)
        isLoose = try? values.decode(Bool.self, forKey: .isLoose)
        lineWords = try? values.decode(String.self, forKey: .lineWords)
        written = try? values.decode(String.self, forKey: .written)
        staysWritten = try? values.decode(Bool.self, forKey: .staysWritten)
        keepsWriting = try? values.decode(Bool.self, forKey: .keepsWriting)
        letters = try? values.decode(MapLetters.self, forKey: .letters)
        slide = try? values.decode(PageItem.Source.self, forKey: .slide)
        cards = (try? values.decode([Int64].self, forKey: .cards)) ?? []
        inside = try? values.decode(PageItem.Source.self, forKey: .inside)
        tucked = try? values.decode(Tucked.self, forKey: .tucked)
    }
}
