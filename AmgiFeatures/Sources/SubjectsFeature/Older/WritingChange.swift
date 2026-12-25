//
//  WritingChange.swift
//  SubjectsFeature
//

import Foundation

/// What someone did between two versions of a document.
enum WritingChange: Hashable, Sendable {
    case addedBoxes(Int), deletedBoxes(Int), changedMap
    case addedPages(Int), deletedPages(Int)
    /// On these pages, counted from zero.
    case wrote([Int]), erased([Int]), rewrote([Int])
    case put([Int]), took([Int]), changed([Int])
    case marked([Int])
    case somethingSmall

    /// How many lines there are in a file of ink.
    struct Ink: Sendable {
        var key: InkKey
        var before: Int
        var after: Int
    }

    /// The most important one first.
    static func all(from old: WritingIndex, to new: WritingIndex, ink: [Ink]) -> [WritingChange] {
        let all = boxes(from: old, to: new) + pages(from: old, to: new) + lines(ink, old, new) + things(from: old, to: new)
            + marks(from: old, to: new)
        return all.isEmpty ? [.somethingSmall] : all
    }

    /// The first page that it was on.
    var page: Int? {
        switch self {
        case .wrote(let pages), .erased(let pages), .rewrote(let pages), .put(let pages), .took(let pages), .changed(let pages),
             .marked(let pages): pages.first
        default: nil
        }
    }

    private static func boxes(from old: WritingIndex, to new: WritingIndex) -> [WritingChange] {
        guard old.map != new.map else { return [] }
        let before = Set((old.map?.boxes ?? []).map(\.id)), after = Set((new.map?.boxes ?? []).map(\.id))
        let added = after.subtracting(before).count, gone = before.subtracting(after).count
        guard added + gone > 0 else { return [.changedMap] }
        return (added > 0 ? [.addedBoxes(added)] : []) + (gone > 0 ? [.deletedBoxes(gone)] : [])
    }

    private static func pages(from old: WritingIndex, to new: WritingIndex) -> [WritingChange] {
        let before = Set((old.notebook?.pages ?? []).map(\.id)), after = Set((new.notebook?.pages ?? []).map(\.id))
        let added = after.subtracting(before).count, gone = before.subtracting(after).count
        return (added > 0 ? [.addedPages(added)] : []) + (gone > 0 ? [.deletedPages(gone)] : [])
    }

    /// The older version is on screen, so its numbers count.
    private static func page(of key: InkKey, _ old: WritingIndex, _ new: WritingIndex) -> Int? {
        switch key {
        case .page(let number): number
        case .sheet(let id): old.notebook?.pages.firstIndex { $0.id == id }
        case .derivation(let id):
            (old.derivations.first { $0.id == id } ?? new.derivations.first { $0.id == id })?.page
                ?? (old.map?.derivation(id) == nil && new.map?.derivation(id) == nil ? nil : 0)
        }
    }

    private static func lines(_ ink: [Ink], _ old: WritingIndex, _ new: WritingIndex) -> [WritingChange] {
        var wrote: Set<Int> = [], erased: Set<Int> = [], rewrote: Set<Int> = []
        for one in ink {
            guard let page = page(of: one.key, old, new), one.before + one.after > 0 else { continue }
            if one.after > one.before {
                wrote.insert(page)
            } else if one.after < one.before {
                erased.insert(page)
            } else {
                rewrote.insert(page)
            }
        }
        return [wrote, erased, rewrote].map { $0.sorted() }.enumerated().compactMap { kind, pages in
            guard !pages.isEmpty else { return nil }
            return kind == 0 ? .wrote(pages) : kind == 1 ? .erased(pages) : .rewrote(pages)
        }
    }

    private static func things(from old: WritingIndex, to new: WritingIndex) -> [WritingChange] {
        // A page can have another number now. That is no change of its things.
        func still(_ items: [PageItem]) -> [UUID: PageItem] {
            Dictionary(items.map { item in
                var item = item
                item.page = 0
                return (item.id, item)
            }, uniquingKeysWith: { $1 })
        }
        let before = still(old.items), after = still(new.items)
        let put = Set(new.items.filter { before[$0.id] == nil }.map(\.page))
        let took = Set(old.items.filter { after[$0.id] == nil }.map(\.page))
        let changed = Set(old.items.filter { after[$0.id] != nil && after[$0.id] != before[$0.id] }.map(\.page))
        return (put.isEmpty ? [] : [.put(put.sorted())]) + (took.isEmpty ? [] : [.took(took.sorted())])
            + (changed.isEmpty ? [] : [.changed(changed.sorted())])
    }

    private static func marks(from old: WritingIndex, to new: WritingIndex) -> [WritingChange] {
        let before = Set(old.highlights.map(\.id) + old.covers.map(\.id) + old.derivations.map(\.id))
        let new = new.highlights.filter { !before.contains($0.id) }.map(\.page)
            + new.covers.filter { !before.contains($0.id) }.map(\.page) + new.derivations.filter { !before.contains($0.id) }.map(\.page)
        return new.isEmpty ? [] : [.marked(Set(new).sorted())]
    }
}
