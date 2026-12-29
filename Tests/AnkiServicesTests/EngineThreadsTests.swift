//
//  EngineThreadsTests.swift
//  AnkiServicesTests
//

import AnkiBackend
import Dispatch
import Foundation
import Testing

/// Calls that wait for the Engine, such as during a backup.
@Suite("Threads of the Engine")
struct EngineThreadsTests {
    private enum Scope { @TaskLocal static var name = "none" }
    private struct Wrong: Error {}

    /// On the threads that all tasks share, the last task would never run.
    @Test(.timeLimit(.minutes(1)))
    func theRestOfTheAppGoesOn() async throws {
        let gate = DispatchSemaphore(value: 0), count = ProcessInfo.processInfo.activeProcessorCount * 3
        let waiting = (0..<count).map { _ in Task.detached { try await backendOffload { gate.wait() } } }
        let other = Task.detached { try? await Task.sleep(for: .milliseconds(50)) }
        await other.value
        for _ in waiting { gate.signal() }
        for call in waiting { try await call.value }
    }

    @Test func aCallStaysInItsTask() async throws {
        let name = try await Scope.$name.withValue("mine") { try await backendOffload { Scope.name } }
        #expect(name == "mine")
        await #expect(throws: Wrong.self) { try await backendOffload { throw Wrong() } }
        let call = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await backendOffload { Task.isCancelled }
        }
        #expect(try await call.value)
    }

    @MainActor
    @Test func itNeverRunsOnTheMainThread() async throws {
        #expect(try await backendOffload { Thread.isMainThread } == false)
    }
}
