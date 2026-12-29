//
//  InTime.swift
//  Handwriting
//

import Foundation

/// An answer that is only worth something when it comes soon.
enum InTime {
    /// - Returns: `nil` when it takes longer. Then nobody waits for it any more,
    ///   even when it never ends.
    static func value<Answer: Sendable>(within limit: Duration, _ work: @escaping @Sendable () async -> Answer) async -> Answer? {
        let (answers, inbox) = AsyncStream.makeStream(of: Answer?.self, bufferingPolicy: .bufferingOldest(1))
        let working = Task { inbox.yield(await work()) }
        let clock = Task {
            try? await Task.sleep(for: limit)
            inbox.yield(nil)
        }
        defer {
            working.cancel()
            clock.cancel()
        }
        var iterator = answers.makeAsyncIterator()
        return await iterator.next() ?? nil
    }
}
