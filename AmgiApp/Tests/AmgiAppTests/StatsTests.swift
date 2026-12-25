import AnkiKit
import Testing
@testable import SubjectsFeature

@Suite("The first page of the statistics")
struct StatsTests {
    private typealias Reviews = ReviewCountsAndTimes.Reviews
    private typealias Counts = ButtonsBuckets.ButtonCounts

    private let record = StudyRecord(ReviewCountsAndTimes(
        count: [0: Reviews(young: 5), -1: Reviews(learn: 10, relearn: 2), -2: Reviews(mature: 40), -5: Reviews(young: 20), -9: Reviews()],
        time: [0: Reviews(young: 20_000), -1: Reviews(learn: 600_000)]
    ))

    @Test func daysAreCounted() {
        #expect(record.answers == [0: 5, -1: 12, -2: 40, -5: 20])
        #expect(record.streak == 3)
        #expect(record.minutes(on: 0) == 1)
        #expect(record.minutes(on: -1) == 10)
        #expect(record.answers(in: -29...0) == 77)
        #expect([0, -1, -2, -3, -5].map { record.level(on: $0) } == [1, 2, 4, 0, 3])
    }

    @Test func theNextStudyDayIsFound() {
        #expect(record.neighbour(of: -2, step: -1) == -5)
        #expect(record.neighbour(of: -2, step: 1) == -1)
        #expect(record.neighbour(of: 0, step: 1) == nil)
        #expect(record.neighbour(of: 1, step: -1) == 0)
    }

    @Test func theSquaresEndWithToday() {
        // A Friday, in a week that starts on Monday.
        let grid = StudyDayGridDays(weeks: 3, weekday: 6, firstWeekday: 2)
        #expect(grid.day(week: 2, row: 4) == 0)
        #expect(grid.day(week: 2, row: 5) == nil)
        #expect(grid.day(week: 1, row: 6) == -5)
        #expect(grid.day(week: 0, row: 0) == -18)
        #expect(grid.day(week: 3, row: 0) == nil)
    }

    @Test func onlyWeakPartsAreNamed() throws {
        func part(_ right: Int) -> WeakPart? {
            WeakPart(deck: DeckInfo(id: DeckID(Int64(right)), name: "\(right)"), name: "\(right)", buttons: Counts(young: [100 - right, 0, right, 0]))
        }
        #expect(part(95) == nil)
        #expect(WeakPart(deck: DeckInfo(id: DeckID(1), name: "A"), name: "A", buttons: Counts(learning: [2, 0, 3, 0])) == nil)
        let worst = WeakPart.worst([30, 80, 50, 70, 60].compactMap(part))
        #expect(worst.map(\.right) == [30, 50, 60, 70])
    }

    @Test @MainActor func aDayIsSearchedExactly() {
        #expect(StudyDayModel.search(0) == "prop:rated=0")
        #expect(StudyDayModel.search(-3, answer: 1) == "prop:rated=-3:1")
    }
}
