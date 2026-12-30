//
//  HandCareTests.swift
//  AmgiAppTests
//

import CoreGraphics
import Testing
@testable import SubjectsFeature

/// When a finger counts as one that moves the paper and is not heard.
@MainActor
@Suite("A paper that does not move")
struct HandCareTests {
    private let screen = CGRect(x: 0, y: 0, width: 1366, height: 1024)

    private func way(from start: CGPoint, by step: CGSize, steps: Int) -> HandCare.Way? {
        var way = HandCare.Way(from: start, in: screen)
        for number in 1...steps { way?.move(to: CGPoint(x: start.x + step.width * CGFloat(number), y: start.y + step.height * CGFloat(number))) }
        return way
    }

    @Test func aLongWayUpOrDownCounts() {
        let start = CGPoint(x: 600, y: 500)
        #expect(way(from: start, by: CGSize(width: 1, height: -8), steps: 12)?.isStuck == true)
        #expect(way(from: start, by: CGSize(width: 0, height: 8), steps: 12)?.isStuck == true)
    }

    @Test func aTapAndALittleStepDoNot() {
        let start = CGPoint(x: 600, y: 500)
        #expect(way(from: start, by: CGSize(width: 0, height: 0.5), steps: 12)?.isStuck == false)
        #expect(way(from: start, by: CGSize(width: 0, height: 5), steps: 8)?.isStuck == false)
    }

    /// The first steps came all at once: the paper had no time to answer.
    @Test func oneLargeStepDoesNot() {
        #expect(way(from: CGPoint(x: 600, y: 500), by: CGSize(width: 0, height: 90), steps: 1)?.isStuck == false)
    }

    /// The paper is as wide as the screen, so there it stays anyway.
    @Test func toTheSideDoesNot() {
        #expect(way(from: CGPoint(x: 600, y: 500), by: CGSize(width: 12, height: 4), steps: 20)?.isStuck == false)
    }

    @Test func theEdgesBelongToTheIPad() {
        for start in [CGPoint(x: 600, y: 10), CGPoint(x: 600, y: 1010), CGPoint(x: 8, y: 500), CGPoint(x: 1360, y: 500)] {
            #expect(HandCare.Way(from: start, in: screen) == nil)
        }
    }
}
