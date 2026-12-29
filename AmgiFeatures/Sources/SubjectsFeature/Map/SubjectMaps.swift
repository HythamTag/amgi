//
//  SubjectMaps.swift
//  SubjectsFeature
//

import AnkiBackend
import CoreGraphics
import Foundation
import Theme

/// The maps of one folder, for a document that wants to put something on one.
struct SubjectMaps: Sendable {
    /// A map that is not open.
    struct Closed: Identifiable, Sendable {
        let file: SubjectFile
        var map: MindMap

        var id: String { file.id }
    }

    let files: SubjectFiles
    let subject: Subject

    func all() -> [Closed] {
        files.contents(of: subject).notebooks.filter(\.isMap).compactMap { file in
            files.writing(on: file, of: subject).loadIndex().map.map { Closed(file: file, map: $0) }
        }
    }

    /// The map that belongs to a document.
    func map(about document: UUID) -> SubjectFile? { all().first { $0.map.about?.document == document }?.file }

    func folder(of map: SubjectFile) -> WritingFolder { files.writing(on: map, of: subject) }

    func create(_ name: String, fill: (inout MindMap) -> Void) throws -> SubjectFile {
        try files.createMap(name, in: subject, fill: fill)
    }

    /// Changes a map on disk. One that is open has to change by itself: it
    /// would save over this.
    func change(_ file: SubjectFile, _ change: (inout MindMap) -> Void) throws {
        let folder = folder(of: file)
        var index = folder.loadNotebook()
        guard var map = index.map else { throw SubjectFileError.gone(file.name) }
        change(&map)
        index.map = map
        try folder.save(index)
    }

    // MARK: Maps in maps

    /// The same, but it still finds the map when that gets another name.
    func lastingSource(of file: SubjectFile) throws -> PageItem.Source {
        var source = source(of: file)
        source.document = try files.makeIdentity(of: file, in: subject)
        return source
    }

    func copyFiles(_ names: Set<String>, from folder: WritingFolder, to file: SubjectFile) throws {
        let target = self.folder(of: file).url
        // A derivation without a line has no file.
        for name in names where !name.hasPrefix("derivation-") || FileManager.default.fileExists(atPath: folder.url.appending(path: name).path) {
            try FileManager.default.copyItem(at: folder.url.appending(path: name), to: target.appending(path: name))
        }
    }

    /// The PDFs of the folder, for a map with all of them.
    func lectures() -> [FolderLecture] {
        files.contents(of: subject).documents.map { file in
            var source = source(of: file)
            source.document = files.identity(of: file, in: subject)
            return FolderLecture(file: file, source: source)
        }
    }

    /// The map of the whole folder, when there is one.
    func ofFolder() -> SubjectFile? { all().first { $0.map.isOfFolder }?.file }

    func createOfFolder() throws -> SubjectFile {
        let lectures = try withIdentities(lectures())
        return try create(subject.name) { map in
            map.isOfFolder = true
            map.add(lectures)
            if map.children(of: map.middle.id).count > 5 { map.shape = .bothSides }
        }
    }

    /// Then a box still finds its lecture when that gets another name.
    func withIdentities(_ lectures: [FolderLecture]) throws -> [FolderLecture] {
        try lectures.map { lecture in
            var lecture = lecture
            lecture.source.document = try files.makeIdentity(of: lecture.file, in: subject)
            return lecture
        }
    }

    func readInside(_ map: MindMap) async -> [UUID: MapInside] {
        guard map.boxes.contains(where: map.holdsMap) else { return [:] }
        return (try? await backendOffload { inside(map) }) ?? [:]
    }

    /// Reads the maps in the boxes of a map.
    func inside(_ map: MindMap) -> [UUID: MapInside] {
        let boxes = map.boxes.filter(map.holdsMap)
        guard !boxes.isEmpty else { return [:] }
        let all = all()
        var found: [UUID: MapInside] = [:]
        for box in boxes {
            var closed: Closed?
            if let source = box.inside {
                let file = files.find(source, in: [subject])?.file
                closed = all.first { $0.file.id == file?.id }
            } else if let document = box.slide?.document {
                closed = all.first { $0.map.about?.document == document }
            }
            guard let closed else {
                // A lecture without a map can get one. A lost map can't.
                if box.inside == nil { found[box.id] = MapInside() }
                continue
            }
            found[box.id] = MapInside(
                source: box.inside ?? source(of: closed.file), preview: MapPreview(closed.map), cards: closed.map.boxes.flatMap(\.cards)
            )
        }
        return found
    }

    /// What opens a file of the folder from another document.
    func source(of file: SubjectFile, box: UUID? = nil) -> PageItem.Source {
        PageItem.Source(subject: subject.id, file: file.id, name: file.name, page: 0, sheet: nil, rect: .zero, document: nil, box: box)
    }
}

extension MindMap {
    /// Where something from a page belongs: below the box of that page, or of
    /// the last one before it.
    func parent(for source: PageItem.Source) -> UUID {
        let near = boxes.filter { $0.slide?.document == source.document && ($0.slide?.slide ?? .max) <= source.slide && $0.parent != nil }
        // Of several boxes for one page the first is the page itself.
        let page = near.compactMap { $0.slide?.slide }.max()
        return near.first { $0.slide?.slide == page }?.id ?? middle.id
    }

    /// One box for each topic, below each other as in the slides.
    /// - Parameter cards: by page, or nothing.
    mutating func add(_ topics: [LectureOutline.Topic], of document: PageItem.Source, cards: [Int: [Int64]] = [:], under parent: UUID? = nil) {
        for topic in topics {
            var box = MapBox(title: topic.title)
            if let page = topic.allPages.min() {
                box.slide = document
                box.slide?.page = page
            }
            var seen: Set<Int64> = []
            box.cards = topic.pages.flatMap { cards[$0] ?? [] }.filter { seen.insert($0).inserted }
            let id = add(box, under: parent ?? middle.id)
            add(topic.below, of: document, cards: cards, under: id)
        }
    }

    /// The box that takes the cards of a page: that of the page itself, or of
    /// the topic that goes on there. `nil` when there is none near enough.
    /// - Parameter title: of a box that was made for one page only.
    func home(of page: Int, in document: PageItem.Source, title: (Int) -> String) -> MapBox? {
        var source = document
        source.page = page
        guard let box = self[parent(for: source)], let start = box.slide?.slide, box.id != middle.id else { return nil }
        return start == page || (page - start < 10 && box.title != title(start)) ? box : nil
    }

    /// Puts cards into the boxes of their pages.
    /// - Parameter title: of a new box, for a page that has none.
    mutating func put(_ cards: [Int: [Int64]], of document: PageItem.Source, title: (Int) -> String) {
        for (page, notes) in cards.sorted(by: { $0.key < $1.key }) {
            var id = home(of: page, in: document, title: title)?.id
            if id == nil {
                var box = MapBox(title: title(page))
                box.slide = document
                box.slide?.page = page
                id = add(box, under: middle.id)
            }
            if let id { change(id) { box in box.cards += notes.filter { !box.cards.contains($0) } } }
        }
    }
}
