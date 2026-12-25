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

/// What only a notebook can do: its pages come, go and move.
extension DocumentModel {
    /// Empty paper behind a page.
    func addPage(after page: Int) {
        guard let notebook = index.notebook else { return }
        addPages([NotebookPage(paper: notebook.paper)], after: page)
    }

    /// PDFs and pictures. When one can't be read, the ones before it stay.
    func addPages(from picked: [PickedPage], after page: Int) throws {
        guard let notebook = index.notebook else { return }
        var new: [NotebookPage] = []
        defer { addPages(new, after: page) }
        for one in picked { new += try folder.addPages(from: one.data, name: one.name, paper: notebook.paper) }
    }

    func addPages(_ new: [NotebookPage], after page: Int) {
        guard isNotebook, !isBoard, !new.isEmpty else { return }
        changePages { $0.insert(new, at: page + 1) }
        show(page: min(page + 1, pageCount - 1))
    }

    /// Each copy lies behind its original, with everything on it but the
    /// derivations.
    func copyPages(_ numbers: Set<Int>) {
        guard let pages = index.notebook?.pages else { return }
        // From the end: the numbers in front stay what they are.
        for number in numbers.filter(pages.indices.contains).sorted(by: >) {
            let old = pages[number]
            let copy = NotebookPage(paper: old.paper, print: old.print, height: old.height)
            let covers = index.covers.filter { $0.page == number }
            let items = index.items.filter { $0.page == number }
            let space = index.space[number]
            changePages {
                $0.insert([copy], at: number + 1)
                $0.items += items.map {
                    PageItem(page: number + 1, rect: $0.rect, content: $0.content, colour: $0.colour)
                }
                $0.covers += covers.map { Cover(id: UUID(), page: number + 1, rect: $0.rect) }
                $0.space[number + 1] = space
            }
            let ink = drawing(for: .sheet(old.id))
            if !ink.strokes.isEmpty { record(ink, for: .sheet(copy.id)) }
        }
        if let first = numbers.min(), numbers.count == 1 { show(page: first + 1) }
    }

    /// Before the page that now has the number `target`.
    func movePages(_ numbers: Set<Int>, before target: Int) {
        changePages { $0.move(numbers, before: target) }
    }

    /// Returns what `restorePages` needs to bring them back.
    @discardableResult
    func deletePages(_ numbers: Set<Int>) -> Set<UUID> {
        guard let pages = index.notebook?.pages else { return [] }
        let ids = Set(numbers.filter(pages.indices.contains).map { pages[$0].id })
        changePages { $0.delete(numbers) }
        save()
        return ids
    }

    func restorePages(_ ids: Set<UUID>) {
        changePages { $0.restore(ids) }
        if let place = index.notebook?.pages.firstIndex(where: { ids.contains($0.id) }) { show(page: place) }
    }

    // MARK: Paper

    /// Starts from `before`, so that another scope takes back what the last
    /// one did to the other pages.
    func setPaper(_ paper: Paper, for scope: PaperScope, page: Int, from before: Notebook) {
        changePages { index in
            guard var notebook = index.notebook else { return }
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
            guard let pages = $0.notebook?.pages, pages.indices.contains(page) else { return }
            let isPaper = new.print == nil
            $0.notebook?.pages[page] = NotebookPage(
                id: pages[page].id, paper: new.paper, print: new.print, height: isPaper ? max(new.height, end) : new.height
            )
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
