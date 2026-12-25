//
//  TimingPlanTests.swift
//  DecksFeatureTests
//

import AnkiKit
import Foundation
import Testing
@testable import DecksFeature

@Suite("Timing plans")
struct TimingPlanTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        return calendar
    }()

    private func january(_ day: Int, _ hour: Int = 9) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour)))
    }

    private var options: DeckConfig.Config {
        var config = DeckConfig.Config()
        config.learnSteps = [1, 10]
        config.relearnSteps = [10]
        config.maximumReviewInterval = 36500
        config.minimumLapseInterval = 1
        config.graduatingIntervalGood = 1
        config.graduatingIntervalEasy = 4
        config.newPerDay = 12
        config.reviewsPerDay = 150
        config.desiredRetention = 0.9
        config.easyDaysPercentages = [1, 1, 1, 1, 1, 0.5, 0]
        config.other = Data(#"{"addon":{"kept":1}}"#.utf8)
        return config
    }

    private func ownTimes() -> TimingPlan {
        var plan = TimingPlan(options)
        plan.kind = .own
        return plan
    }

    @Test func aPlainDeckIsAutomatic() {
        let plan = TimingPlan(options)
        #expect(plan.kind == .automatic)
        #expect(plan.sureness == 90 && plan.newPerDay == 12 && plan.repeatsPerDay == 150)
        #expect(plan.days == [.full, .full, .full, .full, .full, .half, .little])
        #expect(plan.applied(to: options) == options)
    }

    /// The engine gives a first right answer the second step.
    @Test func ownTimesHaveTheFirstOneTwice() {
        let config = ownTimes().applied(to: options)
        #expect(config.learnSteps == [10, 10, 1440, 4320, 10080, 20160, 43200])
        #expect(config.relearnSteps == config.learnSteps)
        #expect(config.maximumReviewInterval == 30)
    }

    @Test func ownTimesReadBackTheSame() {
        let plan = ownTimes()
        #expect(TimingPlan(plan.applied(to: options)) == plan)
    }

    @Test func automaticBringsTheOldOptionsBack() {
        var plan = TimingPlan(ownTimes().applied(to: options))
        plan.kind = .automatic
        #expect(plan.applied(to: ownTimes().applied(to: options)) == options)
    }

    @Test func dataOfAddOnsStays() {
        let config = ownTimes().applied(to: options)
        #expect(String(decoding: config.other, as: UTF8.self).contains(#""addon":{"kept":1}"#))
    }

    // MARK: Until the exam

    private func examOptions(from now: Date, to exam: Date) -> DeckConfig.Config {
        var plan = TimingPlan(options)
        plan.kind = .exam
        plan.exam = exam
        plan.newPerDay = 40
        return plan.applied(to: options, now: now, calendar: calendar)
    }

    @Test func noCardComesBackAfterTheExam() throws {
        let config = examOptions(from: try january(4), to: try january(30, 16))
        #expect(config.maximumReviewInterval == 25)
        #expect(config.learnSteps == options.learnSteps)
    }

    @Test func anExamPlanChangesOnceADay() throws {
        let config = examOptions(from: try january(4), to: try january(30, 16))
        #expect(ExamPlans.change(config, exam: nil, now: try january(4, 23), calendar: calendar) == nil)
        #expect(ExamPlans.change(config, exam: nil, always: true, now: try january(4, 23), calendar: calendar) != nil)
        guard case .plan(let plan)? = ExamPlans.change(config, exam: nil, now: try january(5, 0), calendar: calendar) else {
            Issue.record("The next day has fewer days left")
            return
        }
        let next = plan.applied(to: config, now: try january(5, 0), calendar: calendar)
        #expect(next.maximumReviewInterval == 24)
        #expect(ExamPlans.change(next, exam: nil, now: try january(5, 22), calendar: calendar) == nil)
    }

    @Test func aMovedExamCountsAtOnce() throws {
        let config = examOptions(from: try january(4), to: try january(30, 16))
        #expect(ExamPlans.change(config, exam: try january(30, 16), now: try january(4, 12), calendar: calendar) == nil)
        guard case .plan(let plan)? = ExamPlans.change(config, exam: try january(20), now: try january(4, 12), calendar: calendar) else {
            Issue.record("The exam has moved")
            return
        }
        #expect(plan.applied(to: config, now: try january(4, 12), calendar: calendar).maximumReviewInterval == 15)
    }

    @Test func afterTheExamTheDeckIsAsBefore() throws {
        let config = examOptions(from: try january(4), to: try january(30, 16))
        #expect(ExamPlans.change(config, exam: nil, now: try january(31, 1), calendar: calendar) == .over(options))
    }

    // MARK: Numbers

    @Test func aForecastLosesNoCard() {
        var plan = TimingPlan()
        plan.newPerDay = 10
        plan.repeatsPerDay = 15
        plan.times = [TimeStep(10, .minutes), TimeStep(1, .days), TimeStep(3, .days)]
        let days = TimingForecast.cardsPerDay(plan, waiting: 25, due: [-3: 4, 0: 2, 2: 9, 50: 9], days: 8)
        #expect(days == [16, 20, 20, 9, 10, 10, 5, 0])
    }

    @Test func theWayToTheExamKeepsTheQuietDaysFree() throws {
        let way = try #require(TimingForecast.way(
            to: try january(30), quietDays: 7, waiting: 200, now: try january(4), calendar: calendar
        ))
        #expect(way == .init(daysLeft: 26, newPerDay: 11, mostPerDay: 11, lastNewDay: 18, isLate: false, lectures: .init()))
        #expect(TimingForecast.way(to: try january(3), quietDays: 7, waiting: 200, now: try january(4), calendar: calendar) == nil)
    }
}
