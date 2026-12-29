//
//  PenRest.swift
//  Handwriting
//

package import Foundation

/// Tells when someone has stopped writing, so that nothing changes under the
/// pen. Every line starts the wait again, and so does a pencil that moves just
/// above the paper: whoever lifts it to write on is not done.
package struct PenRest: Sendable {
    /// How long the pen has to rest, in seconds.
    package var wait: TimeInterval

    private var isDown = false
    private var lastLine = Date.distantPast
    private var lastSign = Date.distantPast
    /// How long this person stops between two lines, the newest last.
    private var stops: [TimeInterval] = []

    /// A pencil that lies on the paper trembles too, but nobody thinks above
    /// one spot as long as this.
    private static let longestHover: TimeInterval = 10
    /// A longer stop is a break and says nothing about how someone writes.
    private static let longestStop: TimeInterval = 4
    private static let known = 24

    package init(wait: TimeInterval = ReaderSettings.standardWait) { self.wait = wait }

    // MARK: What the pen does

    package mutating func comesDown(at time: Date) {
        let stop = time.timeIntervalSince(lastLine)
        // A pencil that lost the glass for a moment did not stop.
        if stop > PenCut.pause, stop < Self.longestStop { stops = (stops + [stop]).suffix(Self.known) }
        isDown = true
        lastSign = time
    }

    package mutating func goesUp(at time: Date) {
        isDown = false
        lastLine = time
        lastSign = time
    }

    /// It moves above the paper without touching it.
    package mutating func hovers(at time: Date) {
        guard time.timeIntervalSince(lastLine) < Self.longestHover else { return }
        lastSign = time
    }

    // MARK: When it rests

    /// Who often stops for long within a formula gets more time, but never
    /// more than twice of it.
    package var patience: TimeInterval {
        guard stops.count >= 6 else { return wait }
        let long = stops.sorted()[stops.count * 9 / 10]
        return min(max(wait, long * 1.4), wait * 2)
    }

    /// How long ago the last line ended, also with the pencil above the paper.
    /// `0` while the pen is down.
    package func sinceLine(at time: Date) -> TimeInterval {
        let time = time.timeIntervalSince(lastLine)
        return isDown ? 0 : time < 0 ? .infinity : time
    }

    /// How long nothing has happened. `0` while the pen is down.
    package func quiet(at time: Date) -> TimeInterval {
        guard !isDown else { return 0 }
        let quiet = time.timeIntervalSince(lastSign)
        // The clock of the iPad can be set back. Nobody waits until it is as
        // late again.
        return quiet < -1 ? .infinity : max(quiet, 0)
    }

    /// How long it still takes until the pen has rested, if nothing happens.
    /// `0` once it has.
    /// - Parameter share: of the wait, also more than one.
    package func left(at time: Date, share: Double = 1) -> TimeInterval { max(patience * share - quiet(at: time), 0) }
}
