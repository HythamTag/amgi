//
//  DrawingThreads.swift
//  SubjectsFeature
//

import Dispatch
import Foundation
import Synchronization

/// Threads that do nothing but draw.
///
/// PencilKit loads its paper when it draws ink for the first time, and it holds
/// everybody up until one of the few threads that all tasks of the app share
/// has done that. When all of those are drawing ink themselves, they wait for
/// each other for ever, and nothing in the app loads any more. So no ink is
/// ever drawn on them.
enum DrawingThreads {
    /// Enough for the tiles of a folder, and half of the iPad stays free.
    private static let shared: [DispatchSerialQueue] = (0..<max(2, ProcessInfo.processInfo.activeProcessorCount / 2)).map { new("tiles.\($0)") }
    private static let turn = Mutex(0)

    static func new(_ name: String) -> DispatchSerialQueue { DispatchSerialQueue(label: "amgi.drawing.\(name)", qos: .userInitiated) }

    /// One after the other gets the next one.
    static func next() -> DispatchSerialQueue {
        let number = turn.withLock { turn in
            turn = (turn + 1) % shared.count
            return turn
        }
        return shared[number]
    }

    static func run<Result: Sendable>(_ work: @escaping @Sendable () throws -> Result) async throws -> Result {
        try await withCheckedThrowingContinuation { done in
            next().async { done.resume(with: Swift.Result { try work() }) }
        }
    }
}
