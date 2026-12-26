import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
import CoreGraphics
import Foundation
import Testing
@testable import DecksFeature
@testable import SubjectsFeature

@MainActor
@Suite("Plan")
struct PlanTests {
    /// A Thursday.
    private let eve = StudyDay(Date(timeIntervalSince1970: 1_798_113_600))

    private func source(_ page: Int = 0, folder: String = "RL") -> PageItem.Source {
        PageItem.Source(subject: folder, file: "/06.pdf", name: "06", page: page, sheet: nil, rect: .zero, document: nil, box: nil)
    }

    private func reading(_ last: Int?, minutes: Int = 65) -> PlanTask {
        PlanTask(kind: .read, subject: "RL", source: source(), lastPage: last, day: eve, minutes: minutes)
    }

    // MARK: One thing

    @Test func aThingSaysWhatToDo() {
        #expect(eve.year == 2026 && eve.month == 12 && eve.day == 24 && eve.weekday() == 3)
        #expect(reading(nil).title == "Read 06")
        #expect(reading(0).title == "Read 06, page 1")
        #expect(reading(19).title == "Read 06, page 1 to 20")
        #expect(PlanTask(kind: .solve, words: "Exercise 2 ", source: source(), day: eve, minutes: 30).title == "06, Exercise 2")
        #expect(PlanTask(kind: .solve, source: source(), day: eve, minutes: 30).title == "Solve 06")
        #expect(PlanTask(kind: .exam, day: eve, minutes: 60).title == "Practice exam")
        #expect(PlanTask(kind: .exam, words: "Winter 2025", day: eve, minutes: 60).title == "Winter 2025")
        #expect(PlanTask(kind: .other, words: "Print the formulas", day: eve, minutes: 60).title == "Print the formulas")
    }

    @Test func pagesAreSpreadOverTheNextDays() {
        // The Sunday has a little only.
        var days = StudyDays()
        days.week[6] = .little
        let parts = reading(51).spread(pagesPerDay: 20, days: days)
        #expect(parts.map(\.title) == ["Read 06, page 1 to 20", "Read 06, page 21 to 40", "Read 06, page 41 to 52"])
        #expect(parts.map { eve.days(to: $0.day) } == [0, 1, 2])
        #expect(parts.map(\.minutes) == [25, 25, 15])
        #expect(Set(parts.map(\.id)).count == 3)
        let slow = reading(51).spread(pagesPerDay: 13, days: days)
        #expect(slow.map { eve.days(to: $0.day) } == [0, 1, 2, 4])
        days.free = [eve.adding(1), eve.adding(2)]
        #expect(reading(51).spread(pagesPerDay: 20, days: days).map { eve.days(to: $0.day) } == [0, 4, 5])
        #expect(reading(9).spread(pagesPerDay: 20, days: days).count == 1)
        #expect(reading(nil).spread(pagesPerDay: 20, days: days).count == 1)
        // Every page is there once.
        #expect(reading(51).spread(pagesPerDay: 7, days: days).compactMap(\.pages).flatMap { Array($0) } == Array(0...51))
    }

    @Test func timesReadWell() {
        #expect([5, 60, 65, 120].map(PlanTime.text) == ["5 min", "1 h", "1 h 5 min", "2 h"])
        #expect(PlanTask.minutes(forPages: 20) == 25)
        #expect(PlanTask.minutes(forPages: 1) == 5)
    }

    // MARK: All of it

    @Test func whatIsLeftOverIsNotLost() {
        var done = reading(4)
        done.done = eve
        let late = PlanTask(kind: .solve, words: "a", day: eve.adding(-1), minutes: 10)
        let later = PlanTask(kind: .solve, words: "b", day: eve.adding(-3), minutes: 20)
        var plan = StudyPlan(tasks: [done, late, later, reading(9, minutes: 15)])
        #expect(plan.leftOver(on: eve).map(\.words) == ["b", "a"])
        #expect(plan.tasks(on: eve).map { $0.done == nil } == [true, false])
        #expect(plan.minutes(on: eve) == 15)
        plan.move(Set(plan.leftOver(on: eve).map(\.id)), to: eve)
        #expect(plan.leftOver(on: eve).isEmpty)
        #expect(plan.minutes(on: eve) == 45)
        plan.rename(folder: "RL", to: "Reinforcement Learning")
        #expect(plan.tasks.filter { $0.source != nil }.allSatisfy { $0.source?.subject == "Reinforcement Learning" && $0.subject == $0.source?.subject })
        plan.remove(plan.tasks(in: "Reinforcement Learning"))
        #expect(plan.tasks.map(\.words) == ["a", "b"])
    }

    @Test func aThingOfANewerVersionKeepsItsWords() throws {
        let text = """
        {"tasks":[{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","kind":"watch","words":"Video 3","day":"2026-12-24","minutes":30},{"id":"x"}]}
        """
        let plan = try JSONDecoder().decode(StudyPlan.self, from: Data(text.utf8))
        #expect(plan.tasks.map(\.title) == ["Video 3"])
        #expect(plan.tasks.first?.day == eve)
        #expect(plan.days == StudyDays())
    }

    // MARK: On disk

    private func folder() throws -> URL {
        let root = URL.temporaryDirectory.appending(path: "PlanTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func thePlanIsThereAgainAndCanGoBack() throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PlanStore(root: root), task = reading(19)
        store.change { $0.set(task) }
        store.setFree(true, eve.adding(1))
        store.toggle(task, today: eve)
        let other = PlanStore(root: root)
        other.load()
        #expect(other.plan == store.plan)
        #expect(other.plan.tasks.first?.done == eve)
        #expect(other.days.free == [eve.adding(1)])
        other.leaveOut(other.plan.tasks)
        #expect(other.plan.tasks.isEmpty && other.note != nil)
        other.undo()
        #expect(other.plan == store.plan && other.note == nil)
    }

    @Test func aDamagedPlanIsNotWrittenOver() throws {
        let root = try folder(), file = root.appending(path: "plan.json")
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("{\"tasks\": 5".utf8).write(to: file)
        let store = PlanStore(root: root)
        store.load()
        #expect(store.error != nil)
        store.change { $0.set(reading(3)) }
        #expect(store.plan.tasks.isEmpty)
        #expect(try String(contentsOf: file, encoding: .utf8) == "{\"tasks\": 5")
    }

    // MARK: The month

    @Test func aMonthHasWholeWeeks() {
        let december = CalendarMonth.weeks(of: eve, firstWeekday: 2)
        #expect(december.count == 5)
        #expect(december[0].map { $0?.day } == [nil, 1, 2, 3, 4, 5, 6])
        #expect(december[4].map { $0?.day } == [28, 29, 30, 31, nil, nil, nil])
        #expect(CalendarMonth.weeks(of: eve, firstWeekday: 1)[0].map { $0?.day } == [nil, nil, 1, 2, 3, 4, 5])
        #expect(CalendarMonth.weekdays(firstWeekday: 2) == [0, 1, 2, 3, 4, 5, 6])
        #expect(CalendarMonth.weekdays(firstWeekday: 1) == [6, 0, 1, 2, 3, 4, 5])
        // Every month, both ways.
        var month = CalendarMonth.first(of: eve)
        for step in 1...30 {
            let next = CalendarMonth.first(of: month, plus: 1)
            #expect(next.day == 1 && next.month == month.month % 12 + 1)
            #expect(CalendarMonth.first(of: next, plus: -1) == month)
            #expect(CalendarMonth.first(of: eve, plus: step) == next)
            #expect(CalendarMonth.weeks(of: next).joined().compactMap(\.self).map(\.day) == Array(1...next.days(to: CalendarMonth.first(of: next, plus: 1))))
            month = next
        }
    }

    // MARK: Cards

    @Test func theCardsOfAllDecksCountOnce() async {
        let folder = Subject(url: URL(filePath: "/tmp/RL", directoryHint: .isDirectory))
        let tree = [(7, "RL", 3), (8, "Spanish", 2), (9, "Empty", 0)].map { id, name, cards in
            DeckTreeNode(
                id: DeckID(id), name: name, fullName: name,
                counts: DeckCounts(newCount: 0, learnCount: 0, reviewCount: cards), children: []
            )
        }
        let numbers = withDependencies {
            $0.deckClient.fetchTree = { tree }
            $0.deckClient.fetchDeckConfigContext = { _ in DeckConfigsForUpdate() }
            $0.deckClient.getDeckConfig = { _ in
                DeckConfig(id: DeckConfigID(1), name: "Default", config: .init(newPerDay: 20, reviewsPerDay: 200))
            }
            $0.statsClient.fetchGraphs = { search, _ in
                var graphs = GraphsSnapshot()
                if search.contains("RL") { graphs.futureDue.futureDue = [0: 9, 1: 10, 2: 4] }
                if search.isEmpty { graphs.reviews = ReviewCountsAndTimes(count: [0: .init(learn: 20)], time: [0: .init(learn: 400_000)]) }
                return graphs
            }
        } operation: { withDependencies { $0.collectionStore = CollectionStore(profileID: { "test" }) } operation: { PlanNumbers() } }
        await numbers.load(folders: [folder], settings: [folder.id: SubjectSettings(deckID: 7)], days: StudyDays(), today: eve)
        #expect(numbers.error == nil)
        #expect(numbers.rows.map(\.name) == ["RL", "Spanish"])
        // Today is what the engine says, not the guess.
        #expect(numbers.cards(on: 0) == 5)
        #expect(numbers.cards(on: 1) == 10)
        #expect(numbers.cards(on: -1) == nil)
        #expect(numbers.minutes(on: 1) == 3)
        #expect(numbers.minutes(on: 9) == 0)
        #expect(numbers.parts(on: 0).map(\.cards) == [3, 2])
    }
}
