//
//  ReadingThreads.swift
//  Handwriting
//

import Dispatch
import Foundation

/// Threads that do nothing but read.
///
/// Apple's own reader and the models hold up whoever asks them until they are
/// done. On the few threads that all tasks of the app share, a page with many
/// lines would hold up everything else too. Each has one thread, so its lines
/// are read one after the other: Apple's reader can get stuck with many at once.
final class ReadingThreads: TaskExecutor {
    /// What someone writes now.
    static let words = ReadingThreads("words", .userInitiated)
    /// Whole pages, only to find them again. That can wait.
    static let pages = ReadingThreads("pages", .utility)
    static let formulas = DispatchSerialQueue(label: "amgi.reading.formulas", qos: .userInitiated)

    private let queue: DispatchQueue

    private init(_ name: String, _ quality: DispatchQoS) { queue = DispatchQueue(label: "amgi.reading.\(name)", qos: quality) }

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}
