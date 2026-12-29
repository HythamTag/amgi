import CoreGraphics
import Foundation
@testable import Handwriting
import Testing

/// Two fingers undo and three bring it back. Nothing else that a hand does on
/// the paper may do that.
@Suite("Taps with two and three fingers")
struct FingerTapTests {
    private enum Step {
        case down(Int, CGFloat, CGFloat, TimeInterval)
        case move(Int, CGFloat, CGFloat)
        case up(Int, CGFloat, CGFloat, TimeInterval)
    }

    private func answer(_ steps: Step...) -> FingerTaps<Int>.Answer {
        var taps = FingerTaps<Int>()
        for step in steps {
            let now: FingerTaps<Int>.Answer = switch step {
            case .down(let id, let x, let y, let time): taps.down(id, at: CGPoint(x: x, y: y), time: time)
            case .move(let id, let x, let y): taps.move(id, to: CGPoint(x: x, y: y))
            case .up(let id, let x, let y, let time): taps.up(id, at: CGPoint(x: x, y: y), time: time)
            }
            if now != .wait { return now }
        }
        return .wait
    }

    @Test func twoAndThreeFingersCount() {
        #expect(answer(.down(1, 100, 100, 0), .down(2, 200, 120, 0.05), .up(1, 101, 101, 0.15), .up(2, 200, 121, 0.18)) == .tap(fingers: 2))
        #expect(answer(
            .down(1, 100, 100, 0), .down(2, 200, 120, 0.02), .down(3, 300, 120, 0.06), .up(2, 200, 121, 0.15), .up(1, 101, 101, 0.2), .up(3, 301, 121, 0.22)
        ) == .tap(fingers: 3))
    }

    @Test func nothingElseDoes() {
        #expect(answer(.down(1, 100, 100, 0), .up(1, 100, 100, 0.1)) == .no, "one finger")
        #expect(answer(.down(1, 100, 100, 0), .down(2, 200, 120, 0.3)) == .no, "one after the other")
        #expect(answer(.down(1, 100, 100, 0), .down(2, 200, 120, 0.05), .up(1, 101, 101, 0.6)) == .no, "a hand that rests")
        #expect(answer(.down(1, 100, 100, 0), .down(2, 200, 120, 0.05), .move(1, 120, 100)) == .no, "a scroll or a zoom")
        #expect(answer(.down(1, 100, 100, 0), .down(2, 900, 120, 0.05)) == .no, "two hands")
        #expect(answer(.down(1, 100, 100, 0), .down(2, 200, 120, 0.05), .up(1, 101, 101, 0.08), .down(3, 150, 120, 0.1)) == .no, "drumming")
    }
}
