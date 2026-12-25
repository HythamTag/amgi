//
//  StudyGoalTests.swift
//  DecksFeatureTests
//

import AnkiKit
import AppCore
import Foundation
import Testing
@testable import DecksFeature

@Suite("A number of cards until a date")
struct StudyGoalTests {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 16)) ?? .now

    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: now) ?? now }
    private var goal: StudyGoal { StudyGoal(cards: 90, day: day(29), start: now, started: 40) }

    @Test func theCardsAreDividedOverTheDays() {
        let way = goal.way(waiting: 300, started: 40, now: now)
        #expect(way == StudyGoal.Way(done: 0, left: 90, newPerDay: 3, lastNewDay: 29, isLate: false))
        // More cards in the deck change nothing.
        #expect(goal.way(waiting: 900, started: 40, now: now) == way)
        #expect(goal.way(waiting: 10, started: 40, now: now).newPerDay == 1)
        // Two weeks without cards make the others fuller.
        #expect(goal.way(waiting: 300, started: 40, free: Set(0..<15), now: now).newPerDay == 6)
    }

    @Test func missedDaysAreDividedAgain() {
        let way = goal.way(waiting: 288, started: 52, now: day(10))
        #expect(way.done == 12)
        #expect(way.left == 78)
        #expect(way.newPerDay == 4)
        var started = 40, waiting = 300
        for offset in 0...29 where offset % 7 != 3 {
            let new = goal.way(waiting: waiting, started: started, now: day(offset)).newPerDay
            #expect(new <= 5)
            started += new
            waiting -= new
        }
        #expect(started == 130)
    }

    @Test func aReachedGoalBringsNothingNew() {
        let way = goal.way(waiting: 210, started: 131, now: day(20))
        #expect(way.isReached)
        #expect(way.done == 90)
        #expect(way.newPerDay == 0)
        let late = goal.way(waiting: 250, started: 90, now: day(35))
        #expect(late.isLate)
        #expect(late.newPerDay == 3)
    }

    @Test func onlyTheNumberOfNewCardsChanges() {
        var plan = TimingPlan()
        plan.kind = .goal
        plan.goal = goal
        plan.newPerDay = 3
        var config = DeckConfig.Config()
        config.newPerDay = 20
        let written = plan.applied(to: config, now: now)
        let read = TimingPlan(written)
        #expect(read.kind == .goal)
        #expect(read.goal?.cards == 90)
        #expect(read.goal?.started == 40)
        #expect(written.newPerDay == 3)
        #expect(written.maximumReviewInterval == config.maximumReviewInterval)
        #expect(written.learnSteps == config.learnSteps)
        #expect(TimingMark(in: written.other)?.before?.newPerDay == 20)
    }

    @Test func itIsWorkedOutOnceADay() {
        var plan = TimingPlan()
        plan.kind = .goal
        plan.goal = goal
        let config = plan.applied(to: DeckConfig.Config(), now: now)
        #expect(ExamPlans.change(config, exam: nil, now: now) == nil)
        guard case .plan(let tomorrow)? = ExamPlans.change(config, exam: day(3), now: day(1)) else {
            Issue.record("Nothing happens on the next day")
            return
        }
        // The exam of the folder is not the day of the goal.
        #expect(tomorrow.kind == .goal)
        #expect(tomorrow.exam == nil)
    }
}
