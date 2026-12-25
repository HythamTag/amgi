import AnkiKit
import AppCore
import CoreGraphics
import Foundation
import Testing
@testable import SubjectsFeature

@Suite("New versions of slides")
struct VersionTests {
    private let files = SubjectFiles(root: .temporaryDirectory.appending(path: "VersionTests-\(UUID().uuidString)", directoryHint: .isDirectory))

    // MARK: Which page is which

    private func page(_ text: String, dark: Int = 0) -> PageMatcher.Page {
        var picture = [UInt8](repeating: 250, count: PageMatcher.Page.width * PageMatcher.Page.height)
        // A line of ink that is somewhere else on every page.
        for x in 0..<40 { picture[(10 + dark % 30) * PageMatcher.Page.width + x] = 20 }
        return PageMatcher.Page(text: text, picture: picture)
    }

    private var lecture: [PageMatcher.Page] {
        [
            page("Policy Gradients and how to learn them", dark: 0), page("Why do we need a baseline at all here", dark: 4),
            page("The advantage function compares one action with the others", dark: 8), page("Summary of what we learned today", dark: 12)
        ]
    }

    @Test func theSameFileHasOnlyTheSamePages() {
        let matches = PageMatcher.matches(old: lecture, new: lecture)
        #expect(matches.map(\.old) == [0, 1, 2, 3])
        #expect(matches.map(\.new) == [0, 1, 2, 3])
        #expect(matches.map(\.isSame) == [true, true, true, true])
    }

    @Test func aNewPageMovesTheOthers() {
        var new = lecture
        new.insert(page("An example with a robot that walks through a room", dark: 20), at: 1)
        let matches = PageMatcher.matches(old: lecture, new: new)
        #expect(matches.map(\.old) == [0, 1, 2, 3])
        #expect(matches.map(\.new) == [0, 2, 3, 4])
    }

    @Test func aCorrectedPageIsTheSamePageWithAChange() {
        var new = lecture
        new[2] = page("The advantage function compares one good action with the others", dark: 9)
        new.remove(at: 1)
        let matches = PageMatcher.matches(old: lecture, new: new)
        #expect(matches.map(\.old) == [0, 2, 3])
        #expect(matches.map(\.new) == [0, 1, 2])
        #expect(matches.map(\.isSame) == [true, false, true])
    }

    @Test func theNumberOfThePageIsNoChange() {
        let old = lecture.enumerated().map { number, one in page(one.words.joined(separator: " ") + " \(number + 1)", dark: number * 4) }
        let new = lecture.enumerated().map { number, one in page(one.words.joined(separator: " ") + " \(number + 2)", dark: number * 4) }
        #expect(PageMatcher.matches(old: old, new: new).map(\.isSame) == [true, true, true, true])
    }

    @Test func anotherLectureHasNoPageInCommon() {
        let other = [page("Kinematics of a wheeled robot", dark: 16), page("Configuration space and obstacles in it", dark: 22)]
        let changes = VersionChanges(old: lecture, new: other)
        #expect(changes.matches.isEmpty)
        #expect(changes.isOther)
        #expect(changes.added == 2)
        #expect(changes.gone == 4)
    }

    // MARK: Which file is which

    private func file(_ name: String, _ folder: String = "") -> SubjectFile {
        SubjectFile(url: files.root.appending(path: "RL").appending(path: folder).appending(path: "\(name).pdf"), folder: folder)
    }

    @Test func aNewVersionIsKnownByItsName() {
        let there = [file("05 - Policy Gradient"), file("06 - Actor Critic"), file("Exercise 1", "Exercises")]
        func old(_ name: String, called source: String? = nil, _ folder: String = "") -> String? {
            files.version(of: file(name, folder), called: source ?? name, there: there)?.old.name
        }
        #expect(old("05 - Policy Gradient (updated)") == "05 - Policy Gradient")
        #expect(old("05_Policy_Gradient_v2") == "05 - Policy Gradient")
        #expect(old("05 - Policy Gradient 2", called: "05 - Policy Gradient") == "05 - Policy Gradient")
        // Another number is another lecture.
        #expect(old("07 - Policy Gradient") == nil)
        #expect(old("Exercise 2", "Exercises") == nil)
        #expect(old("Exercise 1 2", "Exercises") == nil)
        // The same name in another folder is something else.
        #expect(old("Exercise 1") == nil)
    }

    @Test func filesFromElsewhereAreFoundToo() {
        let pair = [file("Lecture 3 (corrected)"), file("Lecture 3"), file("Lecture 4"), file("Exam 2024"), file("Exam 2025"), file("Exam 2025 Solution")]
        let found = files.versions(among: pair)
        #expect(found.map(\.old.name) == ["Lecture 3"])
        #expect(found.map(\.new.name) == ["Lecture 3 (corrected)"])
        #expect(files.versions(among: pair, apart: Set(found.map(\.id))).isEmpty)
        // Three of a kind: nobody can know.
        #expect(files.versions(among: pair + [file("Lecture 3 v2")]).isEmpty)
    }

    // MARK: What moves along

    private func write(_ words: String, _ name: String, in subject: Subject) throws -> SubjectFile {
        let url = subject.url.appending(path: "\(name).pdf")
        try Data(words.utf8).write(to: url)
        return SubjectFile(url: url, folder: "")
    }

    @Test func everythingMovesToTheRightPage() async throws {
        let subject = try files.create("RL")
        let old = try write("old", "Lecture 5", in: subject), new = try write("new", "Lecture 5 2", in: subject)
        let writing = files.writing(on: old, of: subject)
        let derivation = Derivation(id: UUID(), title: "Baseline", page: 2, rect: .zero, created: .now)
        var index = WritingIndex(derivations: [derivation], space: [1: 300], lastPage: 2, bookmarks: [0, 1])
        index.covers = [Cover(id: UUID(), page: 1, rect: .zero)]
        index.highlights = [
            Highlight(id: UUID(), page: 2, rects: [.zero], tint: .green, text: "advantage", created: .now),
            Highlight(id: UUID(), page: 1, rects: [.zero], tint: .pink, text: "gone", created: .now)
        ]
        try writing.save(index)
        try writing.save(Data("ink of page 1".utf8), for: .page(0))
        try writing.save(Data("ink of page 2".utf8), for: .page(1))
        try writing.save(Data("ink of page 3".utf8), for: .page(2))
        try writing.save(Data("a long way".utf8), for: .derivation(derivation.id))
        let identity = try files.makeIdentity(of: old, in: subject)
        func link(_ page: Int) -> PageItem.Source {
            PageItem.Source(subject: subject.id, file: old.id, name: old.name, page: page, sheet: nil, rect: .zero, document: identity)
        }
        try files.changeLink(of: NoteID(1), in: subject, to: .slide(link(2)))
        try files.changeLink(of: NoteID(2), in: subject, to: .slide(link(1)))
        #expect(files.writtenPages(of: old, in: subject) == [0, 1, 2])

        // Page 2 is gone, and page 3 is page 4 now.
        let version = NewVersion(old: old, new: new, isNumbered: true)
        let now = try await files.replace(version, pages: [0: 0, 2: 3], in: subject)
        #expect(now.new.id == old.id)
        let newWords = try String(contentsOf: now.new.url, encoding: .utf8), oldWords = try String(contentsOf: now.old.url, encoding: .utf8)
        #expect(newWords == "new")
        #expect(oldWords == "old")
        let contents = files.contents(of: subject)
        #expect(contents.documents == [now.new])
        #expect(contents.oldVersions == [now.old])

        let folder = files.writing(on: now.new, of: subject), moved = folder.loadIndex()
        #expect(moved.derivations.map(\.page) == [3])
        #expect(moved.highlights.map(\.text) == ["advantage"])
        #expect(moved.highlights.map(\.page) == [3])
        #expect(moved.covers.isEmpty)
        #expect(moved.bookmarks == [0])
        #expect(moved.lastPage == 3)
        #expect(folder.ink(.page(0)) == Data("ink of page 1".utf8))
        #expect(folder.ink(.page(1)) == nil)
        #expect(folder.ink(.page(3)) == Data("ink of page 3".utf8))
        #expect(folder.ink(.derivation(derivation.id)) == Data("a long way".utf8))

        // Nothing is lost: the old one has all it had.
        let kept = files.writing(on: now.old, of: subject)
        #expect(kept.loadIndex().highlights.count == 2)
        #expect(kept.ink(.page(1)) == Data("ink of page 2".utf8))

        // A card goes to the page that is the same now, or stays with the old one.
        let links = files.links(of: subject)
        guard case .slide(let first) = links[NoteID(1)], case .slide(let second) = links[NoteID(2)] else {
            Issue.record("a link is gone")
            return
        }
        #expect(first.page == 3)
        #expect(files.find(first, in: [subject])?.file == now.new)
        #expect(second.page == 1)
        #expect(files.find(second, in: [subject])?.file == now.old)
    }

    @Test func writingCanStayOnTheOldPage() async throws {
        let subject = try files.create("ML")
        let old = try write("old", "Trees", in: subject), new = try write("new", "Trees v2", in: subject)
        try files.writing(on: old, of: subject).save(Data("one".utf8), for: .page(0))
        try files.writing(on: old, of: subject).save(Data("two".utf8), for: .page(1))
        let now = try await files.replace(NewVersion(old: old, new: new), pages: [0: 0, 1: 1], leaving: [1], in: subject)
        // It keeps the name that says which version it is.
        #expect(now.new.name == "Trees v2")
        let folder = files.writing(on: now.new, of: subject)
        #expect(folder.ink(.page(0)) == Data("one".utf8))
        #expect(folder.ink(.page(1)) == nil)
        #expect(files.writing(on: now.old, of: subject).ink(.page(1)) == Data("two".utf8))
    }

    @Test func thePlanKnowsTheNewPages() throws {
        let subject = Subject(url: files.root.appending(path: "RL")), old = file("Lecture 5"), day = StudyDay.today()
        func task(_ page: Int, _ last: Int?) -> PlanTask {
            let source = PageItem.Source(subject: subject.id, file: old.id, name: old.name, page: page, sheet: nil, rect: .zero)
            return PlanTask(kind: .read, subject: subject.id, source: source, lastPage: last, day: day, minutes: 20)
        }
        var plan = StudyPlan()
        plan.set(task(0, nil))
        plan.set(task(1, 3))
        plan.replace(NewVersion(old: old, new: file("Lecture 5 v2")), with: file("Lecture 5 v2"), pages: [0: 0, 1: 2, 2: 3, 3: 5], in: subject)
        #expect(plan.tasks.map { $0.source?.name } == ["Lecture 5 v2", "Lecture 5 v2"])
        #expect(plan.tasks.map { $0.source?.page } == [0, 2])
        #expect(plan.tasks.map(\.lastPage) == [nil, 5])
    }
}
