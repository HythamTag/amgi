//
//  ExamClock.swift
//  SubjectsFeature
//

import Foundation

/// The time of one exam. It stands still while nobody writes: on a break, and
/// when the app was closed.
struct ExamClock: Equatable, Sendable {
    /// `nil` without a limit.
    let limit: TimeInterval?
    private var before: TimeInterval
    private var since: Date?

    init(limit: TimeInterval?, used: TimeInterval = 0) {
        self.limit = limit
        before = used
    }

    var isRunning: Bool { since != nil }

    mutating func start(at now: Date = .now) {
        if since == nil { since = now }
    }

    mutating func pause(at now: Date = .now) {
        before = used(at: now)
        since = nil
    }

    /// A clock that was set back does not take time away.
    func used(at now: Date = .now) -> TimeInterval { before + max(since.map { now.timeIntervalSince($0) } ?? 0, 0) }

    /// Below zero when it took longer.
    func left(at now: Date = .now) -> TimeInterval? { limit.map { $0 - used(at: now) } }

    /// When the time is over, while it runs.
    var end: Date? {
        guard let since, let limit, limit > before else { return nil }
        return since.addingTimeInterval(limit - before)
    }

    /// The time left, or the time so far when there is no limit.
    static func text(_ seconds: TimeInterval) -> String {
        let all = Int(abs(seconds).rounded(.down)), sign = seconds <= -1 ? "+" : ""
        let hours = all / 3600, minutes = all / 60 % 60, rest = all % 60
        let end = String(format: "%02d", rest)
        return hours > 0 ? "\(sign)\(hours):\(String(format: "%02d", minutes)):\(end)" : "\(sign)\(minutes):\(end)"
    }
}
