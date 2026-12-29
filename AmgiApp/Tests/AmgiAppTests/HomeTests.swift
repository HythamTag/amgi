import AnkiClients
import SwiftUI
import AnkiKit
import AppCore
import AppShared
import Dependencies
import Foundation
import PencilKit
import Testing
import Theme
@testable import DecksFeature
@testable import Handwriting
@testable import SubjectsFeature

@MainActor
@Suite("Home and folders")
struct HomeTests {
    private func deck(_ id: Int64, _ name: String, _ cards: Int, _ children: [DeckTreeNode] = []) -> DeckTreeNode {
        DeckTreeNode(
            id: DeckID(id), name: name, fullName: name,
            counts: DeckCounts(newCount: cards, learnCount: 0, reviewCount: 0), children: children
        )
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) throws -> Date {
        try #require(berlin.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    private var berlin: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        return calendar
    }

    @Test func noCardCountsTwice() throws {
        let exam = deck(21, "Exam", 8), rl = deck(2, "RL", 38, [exam]), robotics = deck(3, "Robotics", 62)
        let all = deck(1, "KIT", 105, [rl, robotics, deck(4, "Spanish", 5)])
        let now = try date(2026, 12, 24)
        let due = HomeNumbers.due(folders: [
            (id: "rl", name: "Reinforcement Learning", exam: try date(2027, 3, 12), deck: rl),
            (id: "ex", name: "Old Exams", exam: nil, deck: exam),
            (id: "rob", name: "Robotics III", exam: try date(2027, 2, 9), deck: robotics),
        ], in: [all, deck(5, "Empty", 0)], now: now)
        #expect(due.map(\.name) == ["Robotics III", "Reinforcement Learning", "Spanish"])
        #expect(due.reduce(0) { $0 + $1.cards } == 105)
    }

    @Test func aDeckThatOnlyHoldsDecksOffersThose() {
        func names(_ tree: DeckTreeNode) -> [String] { HomeNumbers.due(folders: [], in: [tree]).map(\.name) }
        let inside = [deck(2, "Robotics", 3), deck(3, "RL", 2), deck(4, "Done", 0)]
        #expect(names(deck(1, "KIT", 5, inside)) == ["Robotics", "RL"])
        #expect(names(deck(1, "KIT", 7, inside)) == ["KIT"], "it has cards of its own")
        #expect(names(deck(1, "KIT", 5, [deck(2, "Robotics", 5)])) == ["KIT"])
        #expect(names(deck(1, "KIT", 0)).isEmpty)
    }

    @Test func daysAreCountedAsPeopleDo() throws {
        let evening = try date(2026, 12, 24, 22, 41)
        #expect(HomeNumbers.days(until: try date(2026, 12, 25, 0, 5), from: evening, calendar: berlin) == 1)
        #expect(HomeNumbers.days(until: try date(2027, 2, 9, 17, 30), from: evening, calendar: berlin) == 47)
        #expect(HomeNumbers.days(until: try date(2027, 3, 29, 8), from: evening, calendar: berlin) == 95)
    }

    @Test func minutesComeFromRealAnswersOrNotAtAll() {
        let reviews = ReviewCountsAndTimes(count: [0: .init(learn: 20)], time: [0: .init(learn: 400_000)])
        #expect(CardTime.minutes(for: 60, reviews: reviews) == 20)
        #expect(CardTime.minutes(for: 60, reviews: ReviewCountsAndTimes()) == nil)
    }

    @Test func homeShowsFoldersWithTheirCards() async {
        let tree = [deck(7, "RL", 3), deck(8, "Spanish", 2)]
        let model = withDependencies {
            $0.deckClient.fetchTree = { tree }
            $0.deckClient.fetchDeckConfigContext = { _ in DeckConfigsForUpdate() }
            $0.deckClient.getDeckConfig = { _ in DeckConfig(id: DeckConfigID(1), name: "Default") }
            $0.statsClient.fetchGraphs = { _, _ in GraphsSnapshot() }
        } operation: { withDependencies { $0.collectionStore = CollectionStore(profileID: { "test" }) } operation: { HomeModel() } }
        let folder = Subject(url: URL(filePath: "/tmp/RL", directoryHint: .isDirectory))
        let plain = Subject(url: URL(filePath: "/tmp/Maths", directoryHint: .isDirectory))
        await model.load(folders: [folder, plain], settings: [folder.id: SubjectSettings(deckID: 7), plain.id: SubjectSettings()])
        #expect(model.hasLoaded)
        #expect(model.cards == 5)
        #expect(model.due.map(\.cards) == [3, 2])
        #expect(model.due.first?.folder == folder.id)
        #expect(model.minutes == nil)
        #expect(model.goals.isEmpty)
    }

    /// "100 cards by the 9th" is on the folder, not only in the deck.
    @Test func aFolderShowsItsGoal() async throws {
        var plan = TimingPlan()
        plan.kind = .goal
        let last = try #require(Calendar.current.date(byAdding: .day, value: 9, to: .now))
        plan.goal = StudyGoal(cards: 100, day: last, start: .now, started: 0)
        let options = DeckConfig(id: DeckConfigID(1), name: "Goal", config: plan.applied(to: DeckConfig.Config()))
        let tree = [deck(7, "RL", 3)]
        let model = withDependencies {
            $0.deckClient.fetchTree = { tree }
            $0.deckClient.fetchDeckConfigContext = { _ in DeckConfigsForUpdate() }
            $0.deckClient.getDeckConfig = { _ in options }
            $0.statsClient.fetchGraphs = { _, _ in
                var graphs = GraphsSnapshot()
                graphs.cardCounts.excludingInactive.newCards = 300
                graphs.cardCounts.includingInactive.newCards = 300
                return graphs
            }
        } operation: { withDependencies { $0.collectionStore = CollectionStore(profileID: { "test" }) } operation: { HomeModel() } }
        let folder = Subject(url: URL(filePath: "/tmp/RL", directoryHint: .isDirectory))
        await model.load(folders: [folder], settings: [folder.id: SubjectSettings(deckID: 7)])
        let goal = try #require(model.goals[folder.id])
        #expect(goal.cards == 100)
        #expect(goal.done == 0)
        #expect(goal.newPerDay == 10)
        #expect(OutlookText.short(goal)?.hasPrefix("0 of 100 by") == true)
        // Half of the days are free: the others take twice as many.
        await model.load(folders: [folder], settings: [folder.id: SubjectSettings(deckID: 7)], free: [0, 2, 4, 6, 8])
        #expect(model.goals[folder.id]?.newPerDay == 20)
    }

    // MARK: Folders

    private func store() throws -> (store: FolderStore, root: URL) {
        let root = URL.temporaryDirectory.appending(path: "HomeTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let defaults = try #require(UserDefaults(suiteName: "HomeTests.\(UUID().uuidString)"))
        return (FolderStore(files: SubjectFiles(root: root), recent: RecentFiles(defaults: defaults)), root)
    }

    @Test func aRenamedFolderKeepsItsSettingsAndLastFiles() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        store.startNew()
        store.nameField = "RL"
        let folder = try #require(store.saveName(.new))
        store.change(folder) {
            $0.deckID = 7
            $0.colorName = "teal"
        }
        let notebook = try store.files.createNotebook("Week 1", in: folder)
        _ = try store.open(notebook, of: folder)
        #expect(LastOpened.load(from: store).map(\.file.name) == ["Week 1"])

        store.startRenaming(folder)
        #expect(store.nameField == "RL")
        store.nameField = "Reinforcement Learning"
        let renamed = try #require(store.saveName(.rename(folder)))
        #expect(store.subjects == [renamed])
        #expect(store.settings(of: renamed).deckID == 7)
        #expect(store.settings(of: renamed).tint == .teal)
        #expect(LastOpened.load(from: store).map(\.subject) == [renamed])

        // Put away, it is over. Home doesn't ask to go on there.
        store.change(renamed) { $0.putAway = .now }
        #expect(LastOpened.load(from: store).isEmpty)
        store.change(renamed) { $0.putAway = nil }
        #expect(LastOpened.load(from: store).map(\.subject) == [renamed])

        // It can come back from the Trash, so its last files are only not shown.
        store.delete(renamed)
        #expect(store.subjects.isEmpty)
        #expect(LastOpened.load(from: store).isEmpty)
    }

    /// Before anything was open, Home offers the first lecture of the folder
    /// whose exam comes first, and a folder says what is in it.
    @Test func homeBeginsWithTheLecture() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        var folders: [Subject] = []
        for (name, days) in [("Later", 60.0), ("Soon", 20.0), ("Over", -5.0)] {
            store.startNew()
            store.nameField = name
            let folder = try #require(store.saveName(.new))
            store.change(folder) { $0.examDate = Date.now.addingTimeInterval(days * 86_400) }
            for file in ["Exams/Winter.pdf", "Lectures/1 Start.pdf", "Lectures/2 More.pdf"] {
                let url = folder.url.appending(path: file)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data("%PDF-1.4".utf8).write(to: url)
            }
            folders.append(folder)
        }
        store.load()
        let day = StudyDay(try #require(store.settings(of: folders[1]).examDate))
        #expect(store.exams(on: day).map(\.name) == ["Soon"])
        #expect(store.exams(on: day.adding(1)).isEmpty)
        let first = try #require(LastOpened.first(in: store))
        #expect(first.subject.name == "Soon")
        #expect(first.file.name == "1 Start")

        _ = try store.files.createNotebook("Week 1", in: folders[0])
        let inside = FolderInside(folders[0], in: store)
        #expect(inside.documents == 3 && inside.notebooks == 1)
        #expect(inside.text == "3 PDFs, 1 notebook")
    }

    @Test(arguments: [(4, "Good morning"), (11, "Good morning"), (12, "Good afternoon"), (16, "Good afternoon"), (17, "Good evening"), (2, "Good evening")])
    func theGreetingFitsTheHour(hour: Int, words: String) throws {
        let calendar = Calendar.current
        let time = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: hour, minute: 30)))
        #expect(HomeHead.greeting(at: time, calendar: calendar) == words)
    }

    /// No two folders look the same, and each one keeps its colour.
    @Test func everyFolderGetsItsOwnColour() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["A", "B", "C"] { _ = try store.files.create(name) }
        store.load()
        let tints = store.subjects.map { store.tint(of: $0) }
        #expect(Set(tints).count == 3)

        let first = try #require(store.subjects.first)
        store.delete(first)
        store.load()
        #expect(store.subjects.map { store.tint(of: $0) } == Array(tints.dropFirst()))
        store.startNew()
        store.nameField = "D"
        let new = try #require(store.saveName(.new))
        #expect(store.tint(of: new) == tints[0])
    }

    /// Settings that this version can't read are not written over.
    @Test func aColourDoesNotReplaceDamagedSettings() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try store.files.create("A")
        let file = folder.url.appending(path: "subject.json")
        try Data("?".utf8).write(to: file)
        store.load()
        #expect(store.settings(of: folder).colorName != nil)
        #expect(try Data(contentsOf: file) == Data("?".utf8))
    }

    @Test func aFolderKeepsItsPicture() {
        #expect(CoverArt.Kind("Robotics III") == CoverArt.Kind("robotics iii"))
        let size = CGSize(width: 158, height: 204)
        for kind in CoverArt.Kind.allCases {
            let lines = CoverArt.lines(kind, in: size).boundingRect
            #expect(lines.width > 60 && lines.height > 60, "\(kind)")
        }
    }

    @Test func aNotebookKnowsHowManyPagesItHas() async throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try store.files.create("RL")
        let file = try store.files.createNotebook("Week 1", in: folder)
        let writing = store.files.writing(on: file, of: folder)
        #expect(await PageRenderer().pageCount(of: file, in: writing) == 1)
        let board = try store.files.createNotebook("Ideas", .board(), in: folder)
        #expect(await PageRenderer().pageCount(of: board, in: store.files.writing(on: board, of: folder)) == nil)
    }

    // MARK: Names

    /// Closes a map after someone gave its middle a name.
    private func close(_ file: SubjectFile, _ title: String, in folder: Subject, _ store: FolderStore) throws -> DocumentModel {
        let model = try store.open(file, of: folder), map = try #require(model.map), middle = map.map.middle.id
        map.change { $0.change(middle) { $0.title = title } }
        model.onClosed?()
        return model
    }

    @Test func aMapWithoutANameTakesTheOneOfItsMiddle() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try store.files.create("RL")
        let file = try store.files.createMap(" ", in: folder)
        #expect(file.name == NotebookKind.map.usualName())
        store.load()
        let model = try close(file, "Policy Gradient", in: folder, store)
        #expect(store.files.contents(of: folder).notebooks.map(\.name) == ["Policy Gradient"])
        #expect(LastOpened.load(from: store).map(\.file.name) == ["Policy Gradient"])
        // What is saved after that goes to the new place.
        model.changeIndex { $0.lastPage = 0 }
        model.save()
        #expect(store.files.contents(of: folder).notebooks.count == 1)
        // From here on it keeps its name.
        let again = try close(model.file, "Other", in: folder, store)
        #expect(again.file.name == "Policy Gradient")
    }

    @Test func aMapThatSomeoneNamedKeepsItsName() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try store.files.create("RL")
        let own = try store.rename(try store.files.createMap("", in: folder), to: "Mine", of: folder)
        #expect(try close(own, "Policy Gradient", in: folder, store).file.name == "Mine")
        // A second one with the same middle does not take the place of the first.
        for _ in 0..<2 { _ = try close(try store.files.createMap("", in: folder), "Value: V(s)/Q", in: folder, store) }
        #expect(Set(store.files.contents(of: folder).notebooks.map(\.name)) == ["Mine", "Value - V(s)-Q", "Value - V(s)-Q 2"])
        let empty = try close(try store.files.createMap("", in: folder), " ", in: folder, store)
        #expect(empty.file.name == NotebookKind.map.usualName())
    }

    @Test func aNotebookNeedsNoNameToBegin() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try store.files.create("RL")
        #expect(try store.files.createNotebook("", in: folder).name == NotebookKind.pages.usualName())
        #expect(try store.files.createNotebook("", .board(), in: folder).name == NotebookKind.board.usualName())
        #expect(try store.files.createNotebook("", in: folder).name == NotebookKind.pages.usualName() + " 2")
    }

    @Test func theDaysAwayAreThoseWithoutAnswers() {
        func reviews(_ days: [Int]) -> ReviewCountsAndTimes {
            ReviewCountsAndTimes(count: Dictionary(uniqueKeysWithValues: days.map { ($0, .init(young: 3)) }), time: [:])
        }
        #expect(HomeNumbers.daysAway(reviews([0, -1, -2])) == 0)
        #expect(HomeNumbers.daysAway(reviews([0, -5, -6])) == 4)
        #expect(HomeNumbers.daysAway(reviews([])) == 29)
    }

    // MARK: Trash

    @Test func theTrashGivesEverythingBack() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try store.files.create("RL")
        try Data("pdf".utf8).write(to: folder.url.appending(path: "01.pdf"))
        store.load()
        store.change(folder) { $0.deckID = 7 }
        let file = try #require(store.files.contents(of: folder).documents.first)
        try store.files.writing(on: file, of: folder).save(Data("ink".utf8), for: .page(0))
        let source = PageItem.Source(
            subject: folder.id, file: file.id, name: file.name, page: 0, sheet: nil, rect: .zero, document: nil, box: nil
        )
        store.plan.change { $0.set(PlanTask(kind: .read, subject: folder.id, source: source, day: .today(), minutes: 5)) }
        store.plan.change { $0.set(PlanTask(kind: .other, words: "Ask", subject: folder.id, day: .today(), minutes: 5)) }

        #expect(store.delete(file, of: folder))
        #expect(store.trashCount == 1 && store.files.contents(of: folder).documents.isEmpty)
        #expect(store.plan.plan.tasks.map(\.words) == ["Ask"])
        let undo = try #require(store.note?.undo)
        undo()
        #expect(store.trash.isEmpty && store.note?.undo == nil)
        #expect(store.files.writing(on: file, of: folder).ink(.page(0)) == Data("ink".utf8))
        #expect(store.plan.plan.tasks.count == 2)

        // A folder keeps its deck, and what was planned for it.
        store.delete(folder)
        #expect(store.subjects.isEmpty && store.plan.plan.tasks.isEmpty)
        _ = try store.files.create("RL")
        store.putBack(try #require(store.trash.first))
        #expect(store.subjects.map(\.id) == ["RL", "RL 2"])
        #expect(store.settings["RL 2"]?.deckID == 7)
        #expect(store.plan.plan.tasks.allSatisfy { $0.subject == "RL 2" })
        #expect(store.plan.plan.tasks.compactMap(\.source?.subject) == ["RL 2"])

        store.delete(try #require(store.subjects.first))
        store.deleteForGood(store.trash)
        #expect(store.trash.isEmpty && store.error == nil)
    }

    // MARK: Lectures to come

    @Test func aFolderKnowsWhichFilesAreNews() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try store.files.create("RL"), other = try store.files.create("Other")
        func add(_ name: String, to subject: Subject) throws { try Data("pdf".utf8).write(to: subject.url.appending(path: name)) }
        try add("01.pdf", to: folder)
        store.load()
        store.change(folder) {
            $0.deckID = 7
            $0.deckName = "RL"
        }
        let whole = deck(7, "RL", 0).asDeckInfo, part = deck(8, "RL::01", 0).asDeckInfo
        #expect(store.lectures(of: whole) == nil)
        #expect(store.setLectures(of: part) == nil)
        let set = try #require(store.setLectures(of: whole))
        set(ComingLectures(left: 2, weeks: 2, next: .today().adding(10)))
        #expect(store.lectures(of: whole)?.known == ["/01.pdf"])
        #expect(store.lectures(of: part) == nil)
        let key = store.lecturesKey

        // A new name is no news, and a file from another folder is not one.
        let old = try #require(store.files.contents(of: folder).documents.first)
        try store.rename(old, to: "01 Bandits", of: folder)
        try add("Sheet.pdf", to: other)
        let sheet = try #require(store.files.contents(of: other).documents.first)
        _ = try store.move(sheet, from: other, to: folder)
        #expect(store.lectures(of: whole)?.known == ["/01 Bandits.pdf", "/Sheet.pdf"])
        // The plan needs no new numbers for that.
        #expect(store.lecturesKey == key)

        try add("02.pdf", to: folder)
        var lectures = try #require(store.lectures(of: whole))
        lectures.arrive("/02.pdf", getsCards: true, total: 5)
        store.setLectures(lectures, of: folder)
        #expect(store.lecturesKey != key)
        // It is in the file of the folder.
        #expect(store.files.settings(of: folder).lectures == lectures)
        #expect(store.files.settings(of: other).lectures == nil)
    }

    // MARK: Quick notes

    private var line: PKDrawing {
        let points = (0..<5).map { index in
            PKStrokePoint(
                location: CGPoint(x: 100 + Double(index) * 40, y: 1800), timeOffset: Double(index) / 60, size: CGSize(width: 3, height: 3),
                opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
            )
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))])
    }

    private func quickNote(_ store: FolderStore) throws -> QuickNoteModel {
        let defaults = try #require(UserDefaults(suiteName: "HomeTests.\(UUID().uuidString)"))
        return QuickNoteModel(store: store, tools: WritingTools(defaults: defaults, supportsPencil: true))
    }

    @Test func aQuickNoteWaitsForItsFolder() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try store.files.create("RL")
        store.load()
        #expect(store.unsorted.isEmpty)

        let empty = try quickNote(store)
        empty.write(PKDrawing())
        #expect(empty.finish() && empty.document == nil)
        #expect(!FileManager.default.fileExists(atPath: store.files.unsorted.url.path))

        let note = try quickNote(store)
        note.write(line)
        // It is on disk before anyone says "Done".
        #expect(note.document != nil && !note.isEmpty)
        note.save()
        #expect(store.files.unsortedFiles().count == 1)
        #expect(note.finish())
        let waiting = try #require(store.unsorted.first)
        #expect(store.unsortedCount == 1)
        // It is no folder of its own, and its page holds all lines.
        #expect(store.subjects.map(\.id) == [folder.id])
        let page = try #require(store.files.writing(on: waiting, of: store.files.unsorted).loadIndex().notebook?.pages.first)
        #expect(page.height > 1800)

        _ = try store.open(waiting, of: store.files.unsorted)
        store.plan.change {
            var task = PlanTask(kind: .read, day: .today(), minutes: 5)
            task.source = PageItem.Source(
                subject: store.files.unsorted.id, file: waiting.id, name: waiting.name, page: 0, sheet: nil, rect: .zero, document: nil, box: nil
            )
            $0.set(task)
        }
        let moved = try store.move(waiting, from: store.files.unsorted, to: folder)
        store.load()
        #expect(store.unsorted.isEmpty)
        #expect(store.files.contents(of: folder).notebooks.map(\.id) == [moved.id])
        #expect(LastOpened.load(from: store).map(\.subject.id) == [folder.id])
        #expect(store.plan.plan.tasks.first?.source?.file == moved.id)
        #expect(store.plan.plan.tasks.first?.subject == folder.id)
        #expect(store.files.writing(on: moved, of: folder).ink(note.document?.key(of: 0) ?? .page(0)) != nil)

        // One that is wiped out again leaves nothing behind.
        let wiped = try quickNote(store)
        wiped.write(line)
        wiped.write(PKDrawing())
        #expect(wiped.finish())
        #expect(store.unsorted.isEmpty)
        // Straight into a folder.
        let direct = try quickNote(store)
        direct.write(line)
        direct.folder = folder.id
        #expect(direct.finish())
        #expect(store.unsorted.isEmpty && store.files.contents(of: folder).notebooks.count == 2)
        #expect(throws: SubjectFileError.self) { try store.files.create("not sorted") }
    }

    /// Paper and kind can be chosen, but nobody has to.
    @Test func aQuickNoteCanBeAPageABoardOrAMap() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try store.files.create("RL")
        store.load()
        let defaults = try #require(UserDefaults(suiteName: "HomeTests.\(UUID().uuidString)"))
        func new() -> QuickNoteModel { QuickNoteModel(store: store, tools: WritingTools(defaults: defaults, supportsPencil: true), defaults: defaults) }
        let note = new()
        note.choose(.lines)
        #expect(note.document == nil, "a choice alone makes no file")
        note.write(line)
        #expect(note.document?.index.notebook?.pages.first?.paper.pattern == .lines)
        note.choose(.dots)
        #expect(note.document?.index.notebook?.pages.first?.paper.pattern == .dots)
        #expect(note.ink.strokes.count == 1)
        // What is written stays on its page.
        #expect(note.open(.board) == nil)
        #expect(note.finish())
        // The next one begins with the same paper.
        #expect(new().paper.pattern == .dots)

        let board = try #require(new().open(.board))
        #expect(board.isBoard && board.map == nil)
        let map = new()
        map.folder = folder.id
        let opened = try #require(map.open(.map))
        #expect(opened.map != nil)
        #expect(store.files.contents(of: folder).notebooks.map(\.id) == [opened.file.id])
        #expect(store.unsorted.count == 2)
    }

    @Test func aMovedPDFTakesItsWritingAlong() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        let from = try store.files.create("A"), to = try store.files.create("B")
        let week = from.url.appending(path: "Week 1", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: week, withIntermediateDirectories: true)
        try Data("pdf".utf8).write(to: week.appending(path: "01.pdf"))
        store.load()
        let file = try #require(store.files.contents(of: from).documents.first)
        #expect(file.folder == "Week 1")
        try store.files.writing(on: file, of: from).save(Data("ink".utf8), for: .page(0))
        // Cards point at it, and at something else.
        let identity = try store.files.makeIdentity(of: file, in: from)
        func slide(_ document: UUID) -> CardLinks.Choice {
            .slide(PageItem.Source(subject: "A", file: file.id, name: file.name, page: 0, sheet: nil, rect: .zero, document: document, box: nil))
        }
        try store.files.changeLink(of: NoteID(1), in: from, to: slide(identity))
        try store.files.changeLink(of: NoteID(2), in: from, to: slide(UUID()))
        let moved = try store.move(file, from: from, to: to)
        // The other folder has no "Week 1".
        #expect(moved.id == "/01.pdf")
        #expect(store.files.contents(of: from).documents.isEmpty)
        #expect(store.files.contents(of: to).documents.map(\.id) == [moved.id])
        #expect(store.files.writing(on: moved, of: to).ink(.page(0)) == Data("ink".utf8))
        #expect(!FileManager.default.fileExists(atPath: store.files.writing(on: file, of: from).url.path))
        #expect(store.moves == 1)
        #expect(store.files.links(of: to).all == [NoteID(1): slide(identity)])
        #expect(store.files.links(of: from).all.count == 2)
    }

    @Test func aNameThatIsTakenIsRefused() throws {
        let (store, root) = try store()
        defer { try? FileManager.default.removeItem(at: root) }
        store.nameField = "RL"
        #expect(store.saveName(.new) != nil)
        #expect(store.saveName(.new) == nil)
        #expect(store.error != nil)
        #expect(store.subjects.count == 1)
    }

    /// Settings of older versions know neither colour nor exam, and a newer
    /// colour must not cost the folder its deck.
    @Test func settingsOfOtherVersionsStayReadable() throws {
        let old = try JSONDecoder().decode(SubjectSettings.self, from: Data(#"{"deckID":7,"deckName":"RL"}"#.utf8))
        #expect(old.deckID == 7)
        #expect(old.tint == .blue)
        let new = try JSONDecoder().decode(SubjectSettings.self, from: Data(#"{"deckID":7,"colorName":"gold"}"#.utf8))
        #expect(new.deckID == 7)
        #expect(new.tint == .blue)
    }

    @Test func theLastFilesAreNewestFirstWithoutRepeats() throws {
        let recent = RecentFiles(defaults: try #require(UserDefaults(suiteName: "HomeTests.\(UUID().uuidString)")))
        let folder = Subject(url: URL(filePath: "/tmp/RL", directoryHint: .isDirectory))
        func file(_ number: Int) -> SubjectFile { SubjectFile(url: URL(filePath: "/tmp/RL/\(number).pdf"), folder: "") }
        for number in 1...15 { recent.opened(file(number), in: folder) }
        recent.opened(file(10), in: folder)
        #expect(recent.entries.count == RecentFiles.limit)
        #expect(recent.entries.prefix(3).map(\.file) == ["/10.pdf", "/15.pdf", "/14.pdf"])
    }
}
