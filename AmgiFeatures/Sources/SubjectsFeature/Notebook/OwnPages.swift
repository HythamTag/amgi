//
//  OwnPages.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation

/// Pages of someone's own between the pages of a PDF. The file stays as it is,
/// and so do the numbers of its pages: links, videos and cards go on working.
/// The own ones are counted after the last printed one, in the order in which
/// they came, and nobody ever gets the number of another.
struct OwnPages: Codable, Equatable, Sendable {
    struct Place: Codable, Equatable, Sendable {
        /// `nil` after it was deleted.
        var page: NotebookPage?
        /// The printed page in front of it, counted from zero.
        var after: Int
    }

    /// The number of the first one.
    private(set) var first: Int
    private(set) var places: [Place] = []
    /// Places in `places` as someone reads them, without the deleted ones.
    private(set) var order: [Int] = []
    var deleted: [DeletedPage] = []
    /// For the next new page.
    var paper = Paper()

    init(first: Int) { self.first = first }

    subscript(number: Int) -> NotebookPage? {
        get { places.indices.contains(number - first) ? places[number - first].page : nil }
        set {
            guard let newValue, places.indices.contains(number - first), places[number - first].page != nil else { return }
            places[number - first].page = newValue
        }
    }

    /// The printed page that it lies behind.
    func slide(before number: Int) -> Int? {
        places.indices.contains(number - first) ? places[number - first].after : nil
    }

    /// Which one it is of those behind the same printed page.
    private func rank(of number: Int) -> Int? {
        slide(before: number).map { after in order.filter { places[$0].after == after }.firstIndex(of: number - first) ?? 0 }
    }

    /// Two numbers that say where it is among all pages.
    func place(of number: Int) -> (Int, Int) { (slide(before: number) ?? number, rank(of: number).map { $0 + 1 } ?? 0) }

    /// "3a" is the first one behind page 3.
    func name(of number: Int) -> String? {
        guard let after = slide(before: number), let rank = rank(of: number) else { return nil }
        let letter = String(UnicodeScalar(UInt8(97 + rank % 26)))
        return "\(after + 1)\(letter)" + (rank < 26 ? "" : "\(rank / 26 + 1)")
    }

    var numbers: [Int] { order.map { $0 + first } }

    /// All pages of a document with so many printed ones, as someone reads
    /// them.
    func order(with printed: Int) -> [Int] {
        var all: [Int] = [], own = order[...]
        for page in 0..<printed {
            all.append(page)
            // What lay behind a page that is gone comes at the end.
            while let next = own.first, places[next].after <= page || page == printed - 1 {
                all.append(first + next)
                own.removeFirst()
            }
        }
        return all
    }

    /// Right behind the page `number`, which can be a printed one.
    /// - Returns: their numbers.
    mutating func insert(_ new: [NotebookPage], behind number: Int) -> [Int] {
        let after = slide(before: number) ?? number
        let place = order.firstIndex(of: number - first).map { $0 + 1 } ?? order.firstIndex { places[$0].after >= after } ?? order.count
        let start = places.count
        places += new.map { Place(page: $0, after: after) }
        order.insert(contentsOf: start..<places.count, at: place)
        return (start..<places.count).map { $0 + first }
    }

    mutating func take(_ number: Int) -> NotebookPage? {
        guard let page = self[number] else { return nil }
        places[number - first].page = nil
        order.removeAll { $0 == number - first }
        return page
    }

    mutating func putBack(_ page: NotebookPage, as number: Int) {
        guard places.indices.contains(number - first), places[number - first].page == nil else { return }
        let after = places[number - first].after
        places[number - first].page = page
        order.insert(number - first, at: order.firstIndex { places[$0].after > after } ?? order.count)
    }

    /// The PDF has more pages now.
    mutating func move(first new: Int) {
        for place in deleted.indices { deleted[place].number += new - first }
        first = new
    }

    /// In a new version of the PDF.
    /// - Parameter pages: the new number of every printed page and every own
    ///   one.
    func moved(_ pages: [Int: Int], first new: Int) -> OwnPages {
        var moved = self
        moved.first = new
        for place in places.indices {
            // A printed page that is gone: behind the one that was before it.
            let near = (0...max(places[place].after, 0)).last { pages[$0] != nil }
            moved.places[place].after = near.flatMap { pages[$0] } ?? 0
        }
        moved.order = order.sorted { (moved.places[$0].after, order.firstIndex(of: $0) ?? 0) < (moved.places[$1].after, order.firstIndex(of: $1) ?? 0) }
        for place in deleted.indices { moved.deleted[place].number = pages[deleted[place].number] ?? new }
        return moved
    }

    /// Those of a document that already has some.
    /// Both numbers count on from what is there, see `withOwnPages`.
    mutating func append(_ other: OwnPages) {
        let start = places.count
        places += other.places
        order = (order + other.order.map { $0 + start }).enumerated()
            .sorted { (places[$0.element].after, $0.offset) < (places[$1.element].after, $1.offset) }
            .map(\.element)
        deleted += other.deleted
        paper = other.paper
    }
}

// MARK: Pages of either kind

/// Own paper is a page of a notebook, or one between the pages of a PDF.
extension WritingIndex {
    /// `nil` for a printed page of the document itself.
    func sheet(of page: Int) -> NotebookPage? {
        if let notebook { return notebook.pages.indices.contains(page) ? notebook.pages[page] : nil }
        return own?[page]
    }

    /// Where it is now.
    func page(ofSheet id: UUID) -> Int? {
        if let notebook { return notebook.pages.firstIndex { $0.id == id } }
        return own?.numbers.first { own?[$0]?.id == id }
    }

    /// In the order in which someone reads them.
    var sheets: [NotebookPage] { notebook?.pages ?? own.map { own in own.numbers.compactMap { own[$0] } } ?? [] }

    /// The number of each own page.
    var sheetPages: [UUID: Int] {
        if let notebook { return Dictionary(notebook.pages.enumerated().map { ($1.id, $0) }) { first, _ in first } }
        guard let own else { return [:] }
        return Dictionary(own.numbers.compactMap { number in own[number].map { ($0.id, number) } }) { first, _ in first }
    }

    var deletedPages: [DeletedPage] { notebook?.deleted ?? own?.deleted ?? [] }

    /// The paper of the next new page.
    var newPaper: Paper { notebook?.paper ?? own?.paper ?? Paper() }

    /// As it stands below a page: "3", or "3a" for an own one behind it.
    func name(of page: Int) -> String { (notebook == nil ? own?.name(of: page) : nil) ?? "\(page + 1)" }

    var ownNames: [Int: String] {
        guard let own else { return [:] }
        return Dictionary(uniqueKeysWithValues: own.numbers.compactMap { number in own.name(of: number).map { (number, $0) } })
    }

    /// To sort by, from the first page to the last.
    func place(of page: Int) -> (Int, Int) { (notebook == nil ? own?.place(of: page) : nil) ?? (page, 0) }

    /// The printed page that someone is at.
    func slide(at page: Int) -> Int { (notebook == nil ? own?.slide(before: page) : nil) ?? page }

    mutating func change(sheet page: Int, _ change: (inout NotebookPage) -> Void) {
        guard var sheet = sheet(of: page) else { return }
        change(&sheet)
        if notebook != nil { notebook?.pages[page] = sheet } else { own?[page] = sheet }
    }

    mutating func removeDeleted(_ ids: Set<UUID>) {
        notebook?.deleted.removeAll { ids.contains($0.id) }
        own?.deleted.removeAll { ids.contains($0.id) }
    }

    /// Right behind a page.
    /// - Returns: the numbers of the new ones.
    mutating func insert(_ new: [NotebookPage], behind page: Int, printed: Int) -> [Int] {
        guard !new.isEmpty else { return [] }
        if notebook != nil {
            insert(new, at: page + 1)
            return Array(page + 1...page + new.count)
        }
        var pages = own ?? OwnPages(first: printed)
        let numbers = pages.insert(new, behind: page)
        own = pages
        return numbers
    }

    /// A PDF that was replaced by a longer one: its pages need the numbers.
    mutating func makeRoom(forPrinted count: Int) {
        guard let first = own?.first, first < count else { return }
        renumber { $0 < first ? $0 : $0 + count - first }
        own?.move(first: count)
    }

    mutating func deleteOwn(_ numbers: Set<Int>, now: Date) {
        for number in numbers.sorted() {
            guard let after = own?.slide(before: number), let page = own?.take(number) else { continue }
            let left = leaving(page, number: number, now: now)
            own?.deleted.append(left)
            renumber { $0 == number ? nil : $0 }
            if lastPage == number { lastPage = after }
        }
    }

    mutating func restoreOwn(_ ids: Set<UUID>) {
        for old in own?.deleted.filter({ ids.contains($0.id) }) ?? [] {
            own?.putBack(old.page, as: old.number)
            takeBack(old, as: old.number)
        }
        own?.deleted.removeAll { ids.contains($0.id) }
    }
}
