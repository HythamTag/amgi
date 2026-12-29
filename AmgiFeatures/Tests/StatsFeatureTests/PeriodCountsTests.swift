//
//  PeriodCountsTests.swift
//  StatsFeatureTests
//

import AnkiKit
@testable import StatsCharts
import Testing

struct PeriodCountsTests {
    private let reviews = ReviewCountsAndTimes(
        count: [
            0: .init(learn: 2, relearn: 1, young: 3, mature: 4),
            -1: .init(filtered: 5),
            // The engine can send a day without anything.
            -2: .init(),
            -6: .init(young: 7),
            -7: .init(mature: 100),
        ],
        time: [0: .init(learn: 60_000), -1: .init(filtered: 30_000), -7: .init(mature: 900_000)]
    )

    @Test func aWeekIsTodayAndTheSixDaysBefore() {
        let week = PeriodCounts(reviews, days: 7)
        #expect(week.new == 2 && week.learningAgain == 1 && week.almostKnown == 10 && week.known == 4)
        #expect(week.milliseconds == 90_000)
    }

    /// The page before counts them too.
    @Test func whatWasOnlyPractisedIsAnAnswerAsWell() {
        let week = PeriodCounts(reviews, days: 7)
        #expect(week.practised == 5)
        #expect(week.answers == 22)
    }

    @Test func aDayWithoutAnswersIsNoStudyDay() {
        #expect(PeriodCounts(reviews, days: 7).daysStudied == 3)
        #expect(PeriodCounts(reviews, days: 1).daysStudied == 1)
        #expect(PeriodCounts(.init(), days: 30).daysStudied == 0)
    }

    @Test func allTimeHasEverything() {
        #expect(PeriodCounts(reviews, days: StatsPeriod.all.days).answers == 122)
    }
}
