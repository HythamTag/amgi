//
//  BreakClock.swift
//  ReviewCore
//

public import Foundation

/// How long someone has been studying without a break.
public struct BreakClock: Equatable, Sendable {
    /// So long without an answer was a break already. A long derivation is
    /// not one.
    private static let pause: TimeInterval = 15 * 60

    private var start: Date
    private var last: Date
    public private(set) var cards = 0

    public init(now: Date = .now) {
        start = now
        last = now
    }

    public mutating func answered(at now: Date = .now) {
        if now.timeIntervalSince(last) >= Self.pause || now < last { self = BreakClock(now: now) }
        cards += 1
        last = now
    }

    public var minutes: Int { Int(last.timeIntervalSince(start) / 60) }

    /// - Parameter limit: in minutes; 0 means never.
    public func isDue(after limit: Int) -> Bool { limit > 0 && minutes >= limit }
}
