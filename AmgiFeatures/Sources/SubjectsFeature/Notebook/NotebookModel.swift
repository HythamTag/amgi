//
//  NotebookModel.swift
//  SubjectsFeature
//

import Foundation
import PencilKit

/// Which pages get another paper.
enum PaperScope: CaseIterable, Identifiable {
    case page, notebook, newPages

    var id: Self { self }
}

/// Pages of someone's own: they come, go, and in a notebook they also move.
extension DocumentModel {
    /// Empty paper behind a page.
    func addPage(after page: Int) {
        addPages([NotebookPage(paper: index.newPaper)], after: page)
    }

    /// PDFs and pictures. When one can't be read, the ones before it stay.
    func addPages(from picked: [PickedPage], after page: Int) throws {
        var new: [NotebookPage] = []
        defer { addPages(new, after: page) }
        for one in picked { new += try folder.addPages(from: one.data, name: one.name, paper: index.newPaper) }
    }

    func addPages(_ new: [NotebookPage], after page: Int) {
        guard !isBoard, !isLocked, layout.order.contains(page), !new.isEmpty else { return }
        var numbers: [Int] = []
        let printed = printedCount
        changePages { numbers = $0.insert(new, behind: page, printed: printed) }
        if let first = numbers.first { show(page: first) }
    }

    /// Each copy lies behind its original, with everything on it but the
    /// derivations.
    func copyPages(_ numbers: Set<Int>) {
        var last: Int?
        let printed = printedCount
        // From the end: the numbers in front stay what they are.
        for number in numbers.sorted(by: >) {
            guard let old = index.sheet(of: number) else { continue }
            let copy = NotebookPage(paper: old.paper, print: old.print, height: old.height)
            let covers = index.covers.filter { $0.page == number }
            let items = index.items.filter { $0.page == number }
            let space = index.space[number]
            changePages {
                guard let new = $0.insert([copy], behind: number, printed: printed).first else { return }
                $0.items += items.map { PageItem(page: new, rect: $0.rect, content: $0.content, colour: $0.colour) }
                $0.covers += covers.map { Cover(id: UUID(), page: new, rect: $0.rect) }
                $0.space[new] = space
                last = new
            }
            let ink = drawing(for: .sheet(old.id))
            if !ink.strokes.isEmpty { record(ink, for: .sheet(copy.id)) }
        }
        if let last, numbers.count == 1 { show(page: last) }
    }

    /// Before the page that now has the number `target`.
    func movePages(_ numbers: Set<Int>, before target: Int) {
        changePages { $0.move(numbers, before: target) }
    }

    /// Returns what `restorePages` needs to bring them back.
    @discardableResult
    func deletePages(_ numbers: Set<Int>) -> Set<UUID> {
        let ids = Set(numbers.compactMap { index.sheet(of: $0)?.id })
        guard !ids.isEmpty else { return [] }
        let isHere = ids.contains(index.sheet(of: currentPage)?.id ?? UUID())
        changePages { $0.delete(numbers) }
        if isHere, !isNotebook { show(page: currentPage) }
        save()
        return ids
    }

    func restorePages(_ ids: Set<UUID>) {
        changePages { $0.restore(ids) }
        if let place = ids.compactMap(index.page).min() { show(page: place) }
    }

    // MARK: Paper

    /// Starts from `before`, so that another scope takes back what the last
    /// one did to the other pages.
    func setPaper(_ paper: Paper, for scope: PaperScope, page: Int, from before: Notebook) {
        changePages { index in
            guard var notebook = index.notebook else {
                index.change(sheet: page) { $0.paper = paper }
                index.own?.paper = paper
                return
            }
            let old = Dictionary(uniqueKeysWithValues: before.pages.map { ($0.id, $0.paper) })
            for place in notebook.pages.indices {
                let isMeant = scope == .notebook || (scope == .page && place == page)
                notebook.pages[place].paper = isMeant ? paper : old[notebook.pages[place].id] ?? notebook.pages[place].paper
            }
            notebook.paper = scope == .page ? before.paper : paper
            index.notebook = notebook
        }
    }

    /// Ink stays, only what is below it changes. The page stays long enough
    /// for everything that is written on it.
    func setPrint(_ new: NotebookPage, on page: Int) {
        guard !isBoard else { return }
        let last = lastContent(on: page)
        let end = last > 0 ? (last + 60).rounded(.up) : 0
        changePages {
            guard let old = $0.sheet(of: page) else { return }
            let isPaper = new.print == nil
            $0.change(sheet: page) {
                $0 = NotebookPage(id: old.id, paper: new.paper, print: new.print, height: isPaper ? max(new.height, end) : new.height)
            }
            $0.space[page] = !isPaper && end > new.height ? end - new.height : nil
        }
    }

    func changeNotebook(_ change: (inout Notebook) -> Void) {
        changePages { index in
            guard var notebook = index.notebook else { return }
            change(&notebook)
            index.notebook = notebook
        }
    }

    // MARK: Bookmarks

    func toggleBookmark(_ page: Int) {
        changePages { if $0.bookmarks.remove(page) == nil { $0.bookmarks.insert(page) } }
    }
}
