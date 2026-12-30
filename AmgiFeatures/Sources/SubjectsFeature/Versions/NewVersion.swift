//
//  NewVersion.swift
//  SubjectsFeature
//

import Foundation
import PDFKit
import PencilKit

/// A file that takes the place of another one, such as the corrected slides of
/// a lecture.
struct NewVersion: Identifiable, Hashable, Sendable {
    let old: SubjectFile
    let new: SubjectFile
    /// The new one has a number at the end only because its name was taken.
    var isNumbered = false

    var id: String { old.id + "→" + new.id }
}

/// What is different in it.
struct VersionChanges: Equatable, Sendable {
    var oldCount = 0
    var newCount = 0
    var matches: [PageMatcher.Match] = []

    var same: Int { matches.count { $0.isSame } }
    var changed: [PageMatcher.Match] { matches.filter { !$0.isSame } }
    var added: Int { newCount - matches.count }
    var gone: Int { oldCount - matches.count }
    /// The new page of every old one.
    var pages: [Int: Int] { Dictionary(matches.map { ($0.old, $0.new) }, uniquingKeysWith: { first, _ in first }) }
    /// So few pages fit that it is another document.
    var isOther: Bool { matches.count * 4 < min(oldCount, newCount) }
}

extension VersionChanges {
    @concurrent
    init(from version: NewVersion) async throws {
        async let old = Self.pages(of: version.old), new = Self.pages(of: version.new)
        self.init(old: try await old, new: try await new)
    }

    init(old: [PageMatcher.Page], new: [PageMatcher.Page]) {
        self.init(oldCount: old.count, newCount: new.count, matches: PageMatcher.matches(old: old, new: new))
    }

    @concurrent
    private static func pages(of file: SubjectFile) async throws -> [PageMatcher.Page] {
        guard let document = PDFDocument.opened(file.url) else { throw SubjectFileError.unreadable(file.name) }
        guard !document.isLocked else { throw SubjectFileError.locked(file.name) }
        return (0..<document.pageCount).map { number in
            autoreleasepool {
                let page = document.page(at: number)
                return PageMatcher.Page(text: page?.string ?? "", picture: page?.greys(width: PageMatcher.Page.width, height: PageMatcher.Page.height) ?? [])
            }
        }
    }
}

extension WritingIndex {
    /// What is on these pages, at the page of the other document that they
    /// became. What lies on other pages is left out.
    /// - Parameter all: also the pages whose writing stays: own pages go
    ///   behind them all the same.
    func moved(_ pages: [Int: Int], among all: [Int: Int]? = nil) -> WritingIndex {
        var new = WritingIndex()
        new.space = Dictionary(space.compactMap { page, space in pages[page].map { ($0, space) } }, uniquingKeysWith: max)
        new.side = side
        new.lastPage = pages[lastPage] ?? 0
        if let own { new.own = own.moved(all ?? pages, first: own.places.isEmpty ? own.first : pages[own.first] ?? own.first) }
        new.bookmarks = Set(bookmarks.compactMap { pages[$0] })
        new.hidden = Set(hidden.compactMap { (all ?? pages)[$0] })
        new.derivations = derivations.compactMap { one in
            pages[one.page].map { Derivation(id: one.id, title: one.title, page: $0, rect: one.rect, created: one.created) }
        }
        new.covers = covers.compactMap { one in pages[one.page].map { Cover(id: one.id, page: $0, rect: one.rect) } }
        new.highlights = highlights.compactMap { one in
            pages[one.page].map {
                Highlight(id: one.id, page: $0, rects: one.rects, tint: one.tint, text: one.text, created: one.created)
            }
        }
        new.items = items.compactMap { item in
            pages[item.page].map {
                var item = item
                item.page = $0
                return item
            }
        }
        return new
    }

    /// Printed pages with something on them, apart from ink.
    var usedPages: Set<Int> {
        let all = Set(derivations.map(\.page)).union(covers.map(\.page)).union(highlights.map(\.page)).union(items.map(\.page)).union(bookmarks)
        return own.map { own in all.filter { $0 < own.first } } ?? all
    }

    /// The same with the own pages, that come along as they are.
    /// - Parameters:
    ///   - count: how many pages the new document has.
    ///   - there: what is written on that one already.
    func withOwnPages(_ pages: [Int: Int], printed count: Int, there: WritingIndex) -> [Int: Int] {
        guard let own else { return pages }
        let start = max(count, there.own?.first ?? 0) + (there.own?.places.count ?? 0)
        return pages.merging(own.places.indices.map { (own.first + $0, start + $0) }) { $1 }
    }

    /// Everything on this one that points at a page somewhere else.
    mutating func eachSource(_ change: (inout PageItem.Source) -> Void) {
        for place in items.indices {
            if case .picture(let file, var source?) = items[place].content {
                change(&source)
                items[place].content = .picture(file: file, source: source)
            }
        }
        guard var map else { return }
        if var about = map.about {
            change(&about)
            map.about = about
        }
        let boxes = map.boxes.map { box in
            var box = box
            if var slide = box.slide {
                change(&slide)
                box.slide = slide
            }
            return box
        }
        if boxes != map.boxes { map.setBoxes(boxes) }
        self.map = map
    }
}

extension SubjectFiles {
    static let oldVersionsFolder = "Old Versions"

    /// Words that people add to the name of a corrected file.
    private static let versionWords: Set<String> = [
        "new", "newest", "update", "updated", "correct", "corrected", "correction", "corrections", "fixed", "final", "annotated",
        "inked", "copy", "version", "neu", "korrigiert", "aktualisiert"
    ]

    /// The document that was there before with nearly the same name.
    /// - Parameter name: what the file was called before it came here.
    func version(of new: SubjectFile, called name: String, there: [SubjectFile]) -> NewVersion? {
        let near = there.filter { $0.folder == new.folder }
        if name != new.name, let old = near.first(where: { $0.name == name }) { return NewVersion(old: old, new: new, isNumbered: true) }
        let key = Self.plainName(new.name)
        guard !key.isEmpty else { return nil }
        let alike = near.filter { Self.plainName($0.name) == key }
        return alike.count == 1 ? alike.first.map { NewVersion(old: $0, new: new) } : nil
    }

    /// Two files of the same name but for words like "updated". They can come
    /// from the Files app or over a cable, where nobody can ask.
    /// - Parameter apart: pairs that someone wants to keep both.
    func versions(among documents: [SubjectFile], apart: Set<NewVersion.ID> = []) -> [NewVersion] {
        let groups = Dictionary(grouping: documents) { [$0.folder] + Self.plainName($0.name) }.filter { $0.key.count > 1 && $0.value.count == 2 }
        return groups.values.compactMap { pair in
            // The one with more words is the newer one, or the one that came last.
            func length(_ file: SubjectFile) -> Int { file.name.split { !$0.isLetter && !$0.isNumber }.count }
            let ordered = pair.sorted { (length($0), changed($0)) < (length($1), changed($1)) }
            let version = NewVersion(old: ordered[0], new: ordered[1])
            return apart.contains(version.id) ? nil : version
        }
        .sorted { $0.old.id.localizedStandardCompare($1.old.id) == .orderedAscending }
    }

    /// "05 - Policy Gradient (updated, v2)" is "05 policy gradient".
    static func plainName(_ name: String) -> [String] {
        name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { word in
            !versionWords.contains(word) && !(word.first == "v" && word.count > 1 && word.dropFirst().allSatisfy(\.isNumber))
        }
    }

    /// Someone says themselves that this file is a new version of that one.
    func addVersion(_ source: URL, of old: SubjectFile, in subject: Subject) throws -> NewVersion {
        let isScoped = source.startAccessingSecurityScopedResource()
        defer { if isScoped { source.stopAccessingSecurityScopedResource() } }
        // It can be in the folder already.
        let chosen = source.standardizedFileURL.path
        let same = FileManager.default.contentsEqual(atPath: source.path, andPath: old.url.path)
        guard !same else { throw SubjectFileError.sameFile(old.name) }
        if let there = contents(of: subject).documents.first(where: { $0.url.standardizedFileURL.path == chosen }) {
            return NewVersion(old: old, new: there)
        }
        guard let url = try copyDocument(source, to: old.url.deletingLastPathComponent()) else { throw SubjectFileError.sameFile(old.name) }
        let new = SubjectFile(url: url, folder: old.folder)
        return NewVersion(old: old, new: new, isNumbered: Self.isNumbered(new.name, old.name))
    }

    /// Pages with any writing on them.
    func writtenPages(of file: SubjectFile, in subject: Subject) -> Set<Int> {
        let folder = writing(on: file, of: subject)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.url.path)) ?? []
        let inked = names.compactMap { name -> Int? in
            guard name.hasPrefix("page-"), name.hasSuffix(".ink") else { return nil }
            return Int(name.dropFirst(5).dropLast(4)).map { $0 - 1 }
        }
        return folder.loadIndex().usedPages.union(inked)
    }

    /// The new file takes the name, the links and everything on these pages.
    /// The old one goes to the old versions, with all it had, so nothing is
    /// ever lost.
    /// - Parameters:
    ///   - pages: the new page of every old one.
    ///   - leaving: old pages whose writing stays where it is.
    /// - Returns: both, where they are now.
    @concurrent
    func replace(_ version: NewVersion, pages printed: [Int: Int], leaving: Set<Int> = [], in subject: Subject) async throws -> NewVersion {
        let identity = try makeIdentity(of: version.old, in: subject)
        let writing = writing(on: version.old, of: subject), target = self.writing(on: version.new, of: subject)
        let count = PDFDocument.readable(version.new.url)?.pageCount

        // Everything is made in a copy first: when one step fails, both files
        // are as they were.
        let manager = FileManager.default
        let stage = WritingFolder(url: manager.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
        defer { try? manager.removeItem(at: stage.url) }
        if manager.fileExists(atPath: target.url.path) { try manager.copyItem(at: target.url, to: stage.url) }
        let before = writing.loadIndex()
        let pages = before.withOwnPages(printed, printed: count ?? 0, there: stage.loadIndex())
        try fill(stage, from: writing, before, pages: pages.filter { !leaving.contains($0.key) }, among: pages, identity: identity) { index in
            index.lastPage = pages[before.lastPage] ?? 0
        }
        try turnVideo(of: writing, into: stage, pages: pages, count: count)

        // The old one is a document of its own now.
        var left = before
        left.id = UUID()
        try writing.save(left)
        let old: SubjectFile
        do {
            old = try setAside(version.old, of: subject)
        } catch {
            try? writing.save(before)
            throw error
        }
        if manager.fileExists(atPath: target.url.path) { try manager.removeItem(at: target.url) }
        try manager.createDirectory(at: target.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try manager.moveItem(at: stage.url, to: target.url)
        let takesName = version.isNumbered && version.new.folder == version.old.folder
        let new = takesName ? try rename(version.new, to: version.old.name, of: subject) : version.new
        let turn = SourceTurn(identity: identity, oldIdentity: left.id, pages: pages, old: old, new: new)
        for place in [subject] + ((try? subjects()) ?? []).filter({ $0 != subject }) + [unsorted] { try turn.run(in: place, of: self) }
        return NewVersion(old: old, new: new)
    }

    private func fill(
        _ target: WritingFolder, from writing: WritingFolder, _ before: WritingIndex, pages: [Int: Int], among all: [Int: Int], identity: UUID,
        _ change: (inout WritingIndex) -> Void
    ) throws {
        let moved = before.moved(pages, among: all)
        var index = target.loadIndex()
        index.space.merge(moved.space, uniquingKeysWith: max)
        if let side = moved.side { index.side = side.atLeast(index.side ?? SidePaper()) }
        if let own = moved.own {
            if index.own == nil { index.own = own } else { index.own?.append(own) }
        }
        index.bookmarks.formUnion(moved.bookmarks)
        index.hidden.formUnion(moved.hidden)
        index.derivations += moved.derivations
        index.covers += moved.covers
        index.highlights += moved.highlights
        index.items = moved.items + index.items
        index.id = identity
        change(&index)
        try target.save(index)
        for (old, new) in pages { try copyInk(from: writing, .page(old), to: target, .page(new)) }
        let gone = moved.deletedPages
        for one in moved.sheets.map(\.id) + gone.map(\.id) { try copyInk(from: writing, .sheet(one), to: target, .sheet(one)) }
        for one in moved.derivations + gone.flatMap(\.derivations) { try copyInk(from: writing, .derivation(one.id), to: target, .derivation(one.id)) }
        for name in moved.usedFiles {
            let from = writing.url.appending(path: name), to = target.url.appending(path: name)
            if FileManager.default.fileExists(atPath: from.path), !FileManager.default.fileExists(atPath: to.path) {
                try FileManager.default.copyItem(at: from, to: to)
            }
        }
    }

    private func copyInk(from old: WritingFolder, _ key: InkKey, to new: WritingFolder, _ newKey: InkKey) throws {
        guard let ink = old.ink(key) else { return }
        guard let there = new.ink(newKey), let first = try? PKDrawing(data: there), let second = try? PKDrawing(data: ink) else {
            return try new.save(ink, for: newKey)
        }
        try new.save(first.appending(second).dataRepresentation(), for: newKey)
    }

    private func turnVideo(of old: WritingFolder, into new: WritingFolder, pages: [Int: Int], count: Int?) throws {
        var notes = old.loadVideo()
        guard notes != VideoNotes() else { return }
        notes.videos = notes.videos.mapValues { video in
            var video = video
            video.slides = video.slides?.map { SlideMatcher.Moment(time: $0.time, page: $0.page.flatMap { pages[$0] }) }
            video.pageCount = count ?? video.pageCount
            return video
        }
        try new.save(notes)
    }

    /// "Lecture 5 2" was made from "Lecture 5" because that name was taken.
    static func isNumbered(_ name: String, _ first: String) -> Bool {
        name.hasPrefix(first + " ") && Int(name.dropFirst(first.count + 1)) != nil
    }

    private func setAside(_ file: SubjectFile, of subject: Subject) throws -> SubjectFile {
        let folder = subject.url.appending(path: Self.oldVersionsFolder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = Self.freeURL(file.name, "pdf", in: folder) { url in
            let writing = writing(on: SubjectFile(url: url, folder: Self.oldVersionsFolder), of: subject).url
            return !FileManager.default.fileExists(atPath: writing.path)
        }
        let new = SubjectFile(url: url, folder: Self.oldVersionsFolder)
        let from = writing(on: file, of: subject).url, to = writing(on: new, of: subject).url
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: file.url, to: new.url)
        do {
            if FileManager.default.fileExists(atPath: from.path) { try FileManager.default.moveItem(at: from, to: to) }
        } catch {
            try? FileManager.default.moveItem(at: new.url, to: file.url)
            throw error
        }
        return new
    }
}

/// Cards, pieces of slides and maps go to the page that is the same now. What
/// was on a page that is gone stays with the old version.
struct SourceTurn: Sendable {
    /// Of the document, whatever version it is.
    let identity: UUID
    /// The one that the old version has now.
    let oldIdentity: UUID?
    let pages: [Int: Int]
    let old: SubjectFile
    let new: SubjectFile

    func turn(_ source: inout PageItem.Source) {
        guard source.document == identity else { return }
        let page = pages[source.page]
        if let page { source.page = page } else { source.document = oldIdentity }
        let file = page == nil ? old : new
        source.file = file.id
        source.name = file.name
    }

    func run(in subject: Subject, of files: SubjectFiles) throws {
        var links = files.links(of: subject)
        let before = links
        for (note, choice) in links.all {
            guard case .slide(var source) = choice else { continue }
            turn(&source)
            links[note] = .slide(source)
        }
        if links != before { try files.save(links, of: subject) }
        for file in files.contents(of: subject).all {
            var folder = files.writing(on: file, of: subject)
            // Nobody wrote anything.
            folder.keepsOlder = false
            var index = folder.loadIndex()
            let before = index
            index.eachSource(turn)
            if index != before { try folder.save(index) }
        }
    }
}
