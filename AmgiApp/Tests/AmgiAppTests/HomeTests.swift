import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Testing
import Theme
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
        #expect(HomeNumbers.minutes(for: 60, reviews: reviews) == 20)
        #expect(HomeNumbers.minutes(for: 60, reviews: ReviewCountsAndTimes()) == nil)
    }

    @Test func homeShowsFoldersWithTheirCards() async {
        let tree = [deck(7, "RL", 3), deck(8, "Spanish", 2)]
        let model = withDependencies {
            $0.deckClient.fetchTree = { tree }
            $0.statsClient.fetchGraphs = { _, _ in GraphsSnapshot() }
            $0.collectionStore = CollectionStore(profileID: { "test" })
        } operation: { HomeModel() }
        let folder = Subject(url: URL(filePath: "/tmp/RL", directoryHint: .isDirectory))
        let plain = Subject(url: URL(filePath: "/tmp/Maths", directoryHint: .isDirectory))
        await model.load(folders: [folder, plain], settings: [folder.id: SubjectSettings(deckID: 7), plain.id: SubjectSettings()])
        #expect(model.hasLoaded)
        #expect(model.cards == 5)
        #expect(model.dueByFolder == [folder.id: 3])
        #expect(model.hasDeck == [folder.id])
        #expect(model.minutes == nil)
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

        store.delete(renamed)
        #expect(store.subjects.isEmpty)
        #expect(store.recent.entries.isEmpty)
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
