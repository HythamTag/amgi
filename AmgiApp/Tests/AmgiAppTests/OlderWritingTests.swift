import Foundation
import Testing
@testable import SubjectsFeature

@Suite("How a document was written on before")
struct OlderWritingTests {
    private let folder: WritingFolder
    private let start = Date(timeIntervalSince1970: 1_766_700_000)

    init() throws {
        let url = URL.temporaryDirectory.appending(path: "older-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        folder = WritingFolder(url: url, keepsOlder: true)
    }

    private var history: WritingHistory { WritingHistory(writing: folder.url) }

    /// As `save` does it, at any time.
    private func write(_ words: String?, _ name: String, minute: Double) throws {
        history.keep(name, now: start.addingTimeInterval(minute * 60))
        let file = folder.url.appending(path: name)
        if let words {
            try Data(words.utf8).write(to: file, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func words(_ version: WritingHistory.Version?) -> [String: String] {
        history.files(of: version).compactMapValues { file in
            (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) }
        }
    }

    @Test func aVersionHoldsWhatWasThereTenMinutesBefore() throws {
        try write("a", "page-1.ink", minute: 0)
        try write("ab", "page-1.ink", minute: 5)
        try write("abc", "page-1.ink", minute: 20)
        try write("x", "page-2.ink", minute: 21)
        try write(nil, "page-1.ink", minute: 60)
        let versions = history.versions()
        #expect(versions.count == 3)
        #expect(words(versions[0]) == [:])
        #expect(words(versions[1]) == ["page-1.ink": "ab"])
        #expect(words(versions[2]) == ["page-1.ink": "abc", "page-2.ink": "x"])
        #expect(words(nil) == ["page-2.ink": "x"])
    }

    @Test func goingBackCanBeUndone() throws {
        try write("a", "page-1.ink", minute: 0)
        try write("b", "page-2.ink", minute: 30)
        try write("c", "page-1.ink", minute: 60)
        let versions = history.versions()
        let before = try history.goBack(to: versions[1], now: start.addingTimeInterval(61 * 60))
        #expect(words(nil) == ["page-1.ink": "a"])
        #expect(history.wentBack(after: before))
        #expect(words(before) == ["page-1.ink": "c", "page-2.ink": "b"])
        // The versions before that are the same as ever.
        #expect(words(versions[2]) == ["page-1.ink": "a", "page-2.ink": "b"])
        try history.goBack(to: before, now: start.addingTimeInterval(62 * 60))
        #expect(words(nil) == ["page-1.ink": "c", "page-2.ink": "b"])
    }

    @Test func turningAPageIsNoVersion() throws {
        var index = WritingIndex()
        index.lastPage = 7
        try folder.save(index)
        #expect(history.versions().isEmpty)
        index.bookmarks = [7]
        try folder.save(index)
        #expect(history.versions().count == 1)
        index.lastPage = 9
        try folder.save(index)
        #expect(history.versions().count == 1)
    }

    @Test func linksStillLeadToTheDocument() throws {
        var index = WritingIndex()
        index.bookmarks = [1]
        try folder.save(index)
        let id = UUID()
        index.id = id
        index.bookmarks = [1, 2]
        try folder.save(index)
        let version = try #require(history.versions().first)
        try history.goBack(to: version)
        #expect(folder.loadIndex().id == id)
        #expect(folder.loadIndex().bookmarks.isEmpty)
    }

    @Test func afterTwoDaysOneVersionADayIsLeft() throws {
        for hour in 0..<(24 * 40) where hour % 3 == 0 { try write("\(hour)", "page-1.ink", minute: Double(hour) * 60) }
        let now = start.addingTimeInterval(40 * 86_400), all = history.versions().map { ($0.id, words($0)) }
        history.thin(now: now)
        let left = history.versions()
        #expect(left.allSatisfy { now.timeIntervalSince($0.date) <= 30 * 86_400 })
        #expect((43...48).contains(left.count))
        // What is left is what it was.
        for version in left { #expect(all.first { $0.0 == version.id }?.1 == words(version)) }
    }

    @Test func deletedForGoodIsGoneFromAllVersions() throws {
        let kept = NotebookPage(paper: Paper()), gone = NotebookPage(paper: Paper())
        try WritingFolder(url: folder.url).save(WritingIndex(notebook: Notebook(pages: [kept, gone])))
        try write("ink", InkKey.sheet(gone.id).fileName, minute: -100)
        try write("more", InkKey.sheet(gone.id).fileName, minute: -50)
        var index = folder.loadIndex()
        index.delete([1])
        try folder.save(index)
        folder.dropPages([gone.id], of: &index)
        for version in history.versions() + [nil] {
            #expect(words(version)[InkKey.sheet(gone.id).fileName] == nil)
            let file = try #require(history.files(of: version)["index.json"])
            let old = try JSONDecoder().decode(WritingIndex.self, from: Data(contentsOf: file))
            #expect(old.notebook?.pages.map(\.id) == [kept.id])
            #expect(old.notebook?.deleted.isEmpty == true)
        }
    }

    @Test func namesOfInkAreReadBack() {
        let id = UUID()
        for key in [InkKey.page(12), .sheet(id), .derivation(id)] { #expect(InkKey(fileName: key.fileName) == key) }
        #expect(InkKey(fileName: "index.json") == nil)
        #expect(InkKey(fileName: "page-0.ink") == nil)
    }

    @Test func itSaysWhatWasDone() {
        let first = NotebookPage(paper: Paper()), second = NotebookPage(paper: Paper())
        let old = WritingIndex(notebook: Notebook(pages: [first, second]))
        var new = old
        new.insert([NotebookPage(paper: Paper())], at: 0)
        let ink = [
            WritingChange.Ink(key: .sheet(second.id), before: 3, after: 9), WritingChange.Ink(key: .sheet(first.id), before: 3, after: 1),
            WritingChange.Ink(key: .derivation(UUID()), before: 1, after: 2)
        ]
        #expect(WritingChange.all(from: old, to: new, ink: ink) == [.addedPages(1), .wrote([1]), .erased([0])])
        #expect(WritingChange.all(from: old, to: old, ink: []) == [.somethingSmall])
        let item = PageItem(page: 1, rect: .init(x: 0, y: 0, width: 10, height: 10), content: .picture(file: "a", source: nil))
        new = old
        new.items = [item]
        #expect(WritingChange.all(from: old, to: new, ink: []) == [.put([1])])
        var moved = new
        moved.insert([first], at: 0)
        #expect(WritingChange.all(from: new, to: moved, ink: []).contains(.changed([1])) == false)
        #expect(WritingChange.all(from: new, to: old, ink: []) == [.took([1])])
        #expect(WritingChange.text([.addedPages(2), .wrote([12])], isBoard: false) == "Before you added 2 pages and wrote on page 13")
        #expect(WritingChange.text([.wrote([0])], isBoard: true) == "Before you wrote something")
    }
}
