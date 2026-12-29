//
//  BackendOffload.swift
//  AnkiBackend
//
//  Created by Vladimir Gusev on 20.08.2026.
//

import Dispatch

/// Hops a synchronous Engine call off the caller's actor.
///
/// `AnkiClients` live values — and the handful of feature models that call an
/// `AnkiServices` facade directly — wrap their bodies in this so a
/// `@MainActor` model never runs an RPC, or waits on the backend's global
/// lock, on the main thread. Required because `NonisolatedNonsendingByDefault`
/// makes a bare `async` function run on the *caller's* actor, so declaring a
/// facade `async` is not on its own enough to get off the main thread.
///
/// Not `Task.detached`: the work runs in the *caller's* task on threads of the
/// Engine, so cancellation propagates into it, and task-local values (the
/// `withDependencies` scope among them) survive the hop.
///
/// One hop per facade call: wrap the whole closure body rather than each
/// individual `invoke`, so a body doing several RPCs pays one context
/// switch instead of several.
public func backendOffload<R: Sendable>(
    _ work: @Sendable () throws -> R
) async throws -> R {
    try await withTaskExecutorPreference(EngineThreads.shared) { try await onOwnThread(work) }
}

@concurrent
private func onOwnThread<R: Sendable>(_ work: @Sendable () throws -> R) async throws -> R { try work() }

/// Threads that only wait for the Engine.
///
/// It does one thing at a time, and a backup or an import takes it for
/// seconds. On the few threads that all tasks of the app share, the calls that
/// wait meanwhile would hold up everything else too, such as the pages of a
/// lecture.
final class EngineThreads: TaskExecutor {
    static let shared = EngineThreads()

    private let queue = DispatchQueue(label: "amgi.engine", qos: .userInitiated, attributes: .concurrent)

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}
