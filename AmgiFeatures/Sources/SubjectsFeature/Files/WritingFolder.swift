//
//  WritingFolder.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation

/// A side page: paper of its own for one place of a document.
struct Derivation: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
    /// Counted from zero.
    var page: Int
    /// The formula, in the coordinates of `PaperLayout`.
    let rect: CGRect
    let created: Date
    /// `SidePageKind`.
    var kind: String?
}

/// What belongs to a document besides the ink.
struct WritingIndex: Codable, Equatable, Sendable {
    var derivations: [Derivation] = []
    /// Extra paper below a page, by page.
    var space: [Int: CGFloat] = [:]
    /// Extra paper beside all pages.
    var side: SidePaper?
    var lastPage = 0
    var covers: [Cover] = []
    var bookmarks: Set<Int> = []
    /// Printed pages that someone doesn't want to see. They stay in the file.
    var hidden: Set<Int> = []
    var highlights: [Highlight] = []
    /// Typed words, formulas and pictures, from the lowest to the highest.
    var items: [PageItem] = []
    /// Recent typed items put back into ink, on their original pages.
    var restoredWriting: [RestoredWriting]?
    /// The pages of a notebook. A PDF brings its own.
    var notebook: Notebook?
    /// Own pages between those of a PDF.
    var own: OwnPages?
    /// The boxes and lines on the free page of a map.
    var map: MindMap?
    /// What was on screen last on a board.
    var boardView: BoardView?
    /// For links to this document. They still work when it has another name.
    var id: UUID?
    /// The file that lay beside it last.
    var second: SubjectFile.ID?
    /// On the screen, when it is not the one of all documents.
    var colour: PageColour?
    /// A document can override the existing app-wide setting.
    var turnsWritingIntoType: Bool?
    var showsWritingGuides: Bool?
    var alignsLetters: Bool?
    var fixesLetterShapes: Bool?

    init(
        derivations: [Derivation] = [], space: [Int: CGFloat] = [:], lastPage: Int = 0, covers: [Cover] = [],
        bookmarks: Set<Int> = [], items: [PageItem] = [], notebook: Notebook? = nil
    ) {
        self.derivations = derivations
        self.space = space
        self.lastPage = lastPage
        self.covers = covers
        self.bookmarks = bookmarks
        self.items = items
        self.notebook = notebook
    }

    /// Files of older versions lack the newer keys. They must stay readable:
    /// a file that can't be read is set aside, and its derivations with it.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        derivations = try values.decodeIfPresent([Derivation].self, forKey: .derivations) ?? []
        space = try values.decodeIfPresent([Int: CGFloat].self, forKey: .space) ?? [:]
        side = try? values.decode(SidePaper.self, forKey: .side)
        lastPage = try values.decodeIfPresent(Int.self, forKey: .lastPage) ?? 0
        covers = try values.decodeIfPresent([Cover].self, forKey: .covers) ?? []
        bookmarks = try values.decodeIfPresent(Set<Int>.self, forKey: .bookmarks) ?? []
        hidden = try values.decodeIfPresent(Set<Int>.self, forKey: .hidden) ?? []
        highlights = try values.decodeIfPresent(Readable<Highlight>.self, forKey: .highlights)?.elements ?? []
        items = try values.decodeIfPresent(Readable<PageItem>.self, forKey: .items)?.elements ?? []
        restoredWriting = try? values.decodeIfPresent([RestoredWriting].self, forKey: .restoredWriting)
        notebook = try values.decodeIfPresent(Notebook.self, forKey: .notebook)
        own = try values.decodeIfPresent(OwnPages.self, forKey: .own)
        // As with the pages: a map that can't be read is set aside as a whole.
        map = try values.decodeIfPresent(MindMap.self, forKey: .map)
        boardView = try? values.decode(BoardView.self, forKey: .boardView)
        id = try? values.decode(UUID.self, forKey: .id)
        second = try? values.decode(SubjectFile.ID.self, forKey: .second)
        colour = try? values.decode(PageColour.self, forKey: .colour)
        turnsWritingIntoType = try values.decodeIfPresent(Bool.self, forKey: .turnsWritingIntoType)
        showsWritingGuides = try values.decodeIfPresent(Bool.self, forKey: .showsWritingGuides)
        alignsLetters = try values.decodeIfPresent(Bool.self, forKey: .alignsLetters)
        fixesLetterShapes = try values.decodeIfPresent(Bool.self, forKey: .fixesLetterShapes)
    }

    /// The PDFs, formulas and pictures that its pages show, also the deleted
    /// ones.
    var usedFiles: Set<String> {
        let deleted = deletedPages
        let prints = (sheets + deleted.map(\.page)).compactMap(\.print?.file)
        let restored = restoredWriting?.flatMap { $0.item.files } ?? []
        return Set(prints + (items + deleted.flatMap(\.items)).flatMap(\.files) + (map?.boxes.flatMap(\.files) ?? []) + restored)
    }

    /// In reading order.
    var sortedDerivations: [Derivation] {
        derivations.sorted {
            let first = place(of: $0.page), second = place(of: $1.page)
            return first == second ? ($0.rect.minY, $0.created) < ($1.rect.minY, $1.created) : first < second
        }
    }

    /// The number in the mark on the slide: every page starts at 1.
    func number(of derivation: Derivation) -> Int {
        let onPage = sortedDerivations.filter { $0.page == derivation.page }
        return (onPage.firstIndex { $0.id == derivation.id } ?? 0) + 1
    }
}

struct RestoredWriting: Codable, Equatable, Sendable {
    let item: PageItem
    let page: InkKey
}

enum InkKey: Codable, Hashable, Sendable {
    /// A page of a PDF. It never moves.
    case page(Int)
    /// A page of a notebook. It can move.
    case sheet(UUID)
    case derivation(UUID)

    var fileName: String {
        switch self {
        case .page(let index): "page-\(index + 1).ink"
        case .sheet(let id): "sheet-\(id.uuidString).ink"
        case .derivation(let id): "derivation-\(id.uuidString).ink"
        }
    }
}

/// The folder with everything written on one document. The document itself is
/// never touched. A notebook is such a folder without a document.
struct WritingFolder: Sendable {
    let url: URL
    /// Before something changes, it keeps how it was.
    var keepsOlder = false

    /// `nil` where only the newest counts, as in the try of an exam.
    var history: WritingHistory? { keepsOlder ? WritingHistory(writing: url) : nil }

    private var indexURL: URL { url.appending(path: "index.json") }

    /// `nil` before anything was written.
    var lastChange: Date? { (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate }

    func loadIndex() -> WritingIndex {
        guard let data = try? Data(contentsOf: indexURL) else { return WritingIndex() }
        do {
            return try JSONDecoder().decode(WritingIndex.self, from: data)
        } catch {
            setAside(indexURL)
            return WritingIndex()
        }
    }

    func save(_ index: WritingIndex) throws {
        if let history, !history.holds(indexURL.lastPathComponent), isChange(index) { history.keep(indexURL.lastPathComponent) }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try JSONEncoder().encode(index).write(to: indexURL, options: .atomic)
    }

    /// Not when only another page is on screen.
    private func isChange(_ index: WritingIndex) -> Bool {
        guard let data = try? Data(contentsOf: indexURL) else { return index.written != WritingIndex() }
        guard let old = try? JSONDecoder().decode(WritingIndex.self, from: data) else { return true }
        return old.written != index.written
    }

    func ink(_ key: InkKey) -> Data? {
        try? Data(contentsOf: url.appending(path: key.fileName))
    }

    /// `nil` removes the file: an empty page needs none.
    func save(_ ink: Data?, for key: InkKey) throws {
        history?.keep(key.fileName)
        let file = url.appending(path: key.fileName)
        if let ink {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try ink.write(to: file, options: .atomic)
        } else if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
    }

    // MARK: Files of items

    /// Returns the name of the new file. A file never changes: “Undo” may need
    /// the old one.
    func addItemFile(_ data: Data, kind: String, type: String) throws -> String {
        let name = "\(kind)-\(UUID().uuidString).\(type)"
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try data.write(to: url.appending(path: name), options: .atomic)
        return name
    }

    /// Size of a formula as it was drawn first.
    func formulaSize(_ file: String) -> CGSize {
        CGPDFDocument(url.appending(path: file) as CFURL)?.page(at: 1)?.getBoxRect(.mediaBox).size ?? .zero
    }

    /// Files that no item shows any more, a month after they came. Never when
    /// the list of the items was damaged once: it may not know all of them.
    func dropUnusedItemFiles(of index: WritingIndex, now: Date = .now) {
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        guard !files.contains(where: { $0.pathExtension.hasPrefix("damaged") }) else { return }
        let beside = index.derivations + index.deletedPages.flatMap(\.derivations)
        var used = index.usedFiles.union(history?.usedFiles ?? []).union(beside.map { InkKey.derivation($0.id).fileName })
        // What was read in a derivation goes together with it.
        used.formUnion(used.filter { $0.hasPrefix("derivation-") }.map { "typed-" + $0.dropFirst("derivation-".count).dropLast(".ink".count) + ".json" })
        for file in files {
            let name = file.lastPathComponent
            guard (["formula-", "picture-", "writing-", "typed-"] + (index.map == nil ? [] : ["derivation-"])).contains(where: name.hasPrefix), !used.contains(name),
                  let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  now.timeIntervalSince(date) > Double(DeletedPage.days) * 86_400 else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    // MARK: Damage

    /// Ink that can't be read is kept under another name, so that the next
    /// stroke does not replace it.
    func setAside(_ key: InkKey) {
        setAside(url.appending(path: key.fileName))
    }

    private func setAside(_ file: URL) {
        let kept = file.appendingPathExtension("damaged-\(Int(Date.now.timeIntervalSince1970))")
        try? FileManager.default.moveItem(at: file, to: kept)
    }
}
