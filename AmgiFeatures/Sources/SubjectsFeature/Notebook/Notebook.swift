//
//  Notebook.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Theme

/// Own pages, in their order. What is written on them lies beside, in one file
/// for each page.
struct Notebook: Equatable, Sendable {
    var pages: [NotebookPage] = []
    /// For the next new page.
    var paper = Paper()
    var coverName = FolderTint.blue.rawValue
    /// A new page comes when the writing reaches the end of the last one.
    var growsByItself = true
    var deleted: [DeletedPage] = []

    /// A colour of a newer version that this one does not know is blue.
    var cover: FolderTint { FolderTint(rawValue: coverName) ?? .blue }

    /// One free page without an end, instead of sheets.
    var isBoard: Bool { pages.first?.width != nil }

    static func board(paper: Paper = .board, cover: FolderTint = .blue) -> Notebook {
        Notebook(pages: [.board(paper: paper)], paper: paper, coverName: cover.rawValue, growsByItself: false)
    }

    /// As in the shop: one empty page to start with.
    static func new(paper: Paper = Paper(), cover: FolderTint = .blue, growsByItself: Bool = true) -> Notebook {
        Notebook(pages: [NotebookPage(paper: paper)], paper: paper, coverName: cover.rawValue, growsByItself: growsByItself)
    }
}

extension Notebook: Codable {
    private enum CodingKeys: String, CodingKey { case pages, paper, coverName, growsByItself, deleted }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        pages = try values.decode([NotebookPage].self, forKey: .pages)
        paper = try values.decodeIfPresent(Paper.self, forKey: .paper) ?? Paper()
        coverName = try values.decodeIfPresent(String.self, forKey: .coverName) ?? FolderTint.blue.rawValue
        growsByItself = try values.decodeIfPresent(Bool.self, forKey: .growsByItself) ?? true
        deleted = try values.decodeIfPresent([DeletedPage].self, forKey: .deleted) ?? []
    }
}

struct NotebookPage: Codable, Identifiable, Hashable, Sendable {
    /// A page of a PDF in the folder of the notebook, instead of paper.
    struct Print: Codable, Hashable, Sendable {
        var file: String
        /// Counted from zero.
        var page: Int
    }

    /// A sheet of A4, 1000 wide.
    static let sheetHeight: CGFloat = 1414

    let id: UUID
    var paper: Paper
    var print: Print?
    /// Only a board has one. A sheet is always as wide as `PaperLayout` says.
    var width: CGFloat?
    var height: CGFloat
    /// Of a map: the paper that came to the left and above since it was new.
    /// Everything on it moved by as much.
    var added: CGSize?

    /// Six screens to every side from the middle, where it starts. To the
    /// right and down it grows.
    static let boardSide: CGFloat = 12_000

    static func board(id: UUID = UUID(), paper: Paper) -> NotebookPage {
        var page = NotebookPage(id: id, paper: paper, height: boardSide)
        page.width = boardSide
        return page
    }

    init(id: UUID = UUID(), paper: Paper, print: Print? = nil, height: CGFloat = NotebookPage.sheetHeight) {
        self.id = id
        self.paper = paper
        self.print = print
        self.height = height
    }

    var size: CGSize { CGSize(width: width ?? PaperLayout.pageWidth, height: height) }
}

/// A page that was taken out, with everything that belongs to it.
struct DeletedPage: Codable, Identifiable, Equatable, Sendable {
    /// After that it is gone for good.
    static let days = 30

    var page: NotebookPage
    var number: Int
    var date: Date
    var derivations: [Derivation]
    var covers: [Cover]
    var items: [PageItem] = []
    var isBookmarked: Bool

    var id: UUID { page.id }

    func isOver(_ now: Date) -> Bool { now.timeIntervalSince(date) > Double(Self.days) * 86_400 }
}

extension DeletedPage {
    private enum CodingKeys: String, CodingKey { case page, number, date, derivations, covers, items, isBookmarked }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        page = try values.decode(NotebookPage.self, forKey: .page)
        number = try values.decode(Int.self, forKey: .number)
        date = try values.decode(Date.self, forKey: .date)
        derivations = try values.decode([Derivation].self, forKey: .derivations)
        covers = try values.decode([Cover].self, forKey: .covers)
        items = try values.decodeIfPresent(Readable<PageItem>.self, forKey: .items)?.elements ?? []
        isBookmarked = try values.decode(Bool.self, forKey: .isBookmarked)
    }
}

// MARK: Changes to the pages

/// Everything on a page knows its number. So a page never comes or goes
/// without the numbers of the others.
extension WritingIndex {
    /// `new` gives each page its new number, or `nil` when it is gone.
    mutating func renumber(_ new: (Int) -> Int?) {
        derivations = derivations.renumbered(new)
        covers = covers.renumbered(new)
        items = items.renumbered(new)
        space = Dictionary(uniqueKeysWithValues: space.compactMap { page, height in new(page).map { ($0, height) } })
        bookmarks = Set(bookmarks.compactMap(new))
        lastPage = new(lastPage) ?? lastPage
    }

    mutating func insert(_ new: [NotebookPage], at number: Int) {
        guard let count = notebook?.pages.count, !new.isEmpty else { return }
        let place = min(max(number, 0), count)
        notebook?.pages.insert(contentsOf: new, at: place)
        renumber { $0 >= place ? $0 + new.count : $0 }
    }

    /// Puts pages, in their present order, before the page that now has the
    /// number `target`. `target` can also be the end.
    mutating func move(_ numbers: Set<Int>, before target: Int) {
        guard let pages = notebook?.pages else { return }
        let all = Array(pages.indices)
        let moved = all.filter(numbers.contains)
        let place = min(max(target, 0), all.count)
        let order = all.filter { $0 < place && !numbers.contains($0) } + moved
            + all.filter { $0 >= place && !numbers.contains($0) }
        guard order != all else { return }
        notebook?.pages = order.map { pages[$0] }
        let newNumbers = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        renumber { newNumbers[$0] }
    }

    /// A notebook always keeps one page: without the others, an empty one comes.
    mutating func delete(_ numbers: Set<Int>, now: Date = .now) {
        guard let pages = notebook?.pages else { return deleteOwn(numbers, now: now) }
        let gone = numbers.filter(pages.indices.contains)
        guard !gone.isEmpty else { return }
        for number in gone.sorted() {
            let left = leaving(pages[number], number: number, now: now)
            notebook?.deleted.append(left)
        }
        let left = pages.indices.filter { !gone.contains($0) }
        let empty = NotebookPage(paper: notebook?.paper ?? Paper())
        notebook?.pages = left.isEmpty ? [empty] : left.map { pages[$0] }
        let newNumbers = Dictionary(uniqueKeysWithValues: left.enumerated().map { ($1, $0) })
        let nearest = left.filter { $0 < lastPage }.count
        renumber { newNumbers[$0] }
        lastPage = min(nearest, max(left.count - 1, 0))
    }

    /// Back to where they were, as far as that place still exists.
    mutating func restore(_ ids: Set<UUID>) {
        guard let deleted = notebook?.deleted.filter({ ids.contains($0.id) }) else { return restoreOwn(ids) }
        notebook?.deleted.removeAll { ids.contains($0.id) }
        for old in deleted.sorted(by: { $0.number < $1.number }) {
            let number = min(old.number, notebook?.pages.count ?? 0)
            insert([old.page], at: number)
            takeBack(old, as: number)
        }
    }

    /// A page with everything that goes with it.
    func leaving(_ page: NotebookPage, number: Int, now: Date) -> DeletedPage {
        DeletedPage(
            page: page, number: number, date: now,
            derivations: derivations.filter { $0.page == number }, covers: covers.filter { $0.page == number },
            items: items.filter { $0.page == number }, isBookmarked: bookmarks.contains(number)
        )
    }

    mutating func takeBack(_ old: DeletedPage, as number: Int) {
        derivations += old.derivations.renumbered { _ in number }
        covers += old.covers.renumbered { _ in number }
        items += old.items.renumbered { _ in number }
        if old.isBookmarked { bookmarks.insert(number) }
    }
}
