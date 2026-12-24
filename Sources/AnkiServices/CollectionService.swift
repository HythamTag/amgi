//
//  CollectionService.swift
//  AnkiServices
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct CollectionService: Sendable {
    public var checkDatabase: @Sendable () throws -> [String]
    /// Undoes the last operation and returns the number of its step.
    public var undoLast: @Sendable () throws -> UInt32
    /// The number of the most recent step; see `undoLast`.
    public var lastStep: @Sendable () throws -> UInt32
}

extension CollectionService: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            checkDatabase: {
                try backend.invoke(.checkDatabase)
            },
            undoLast: {
                try backend.invoke(.undoLastStep)
            },
            lastStep: {
                try backend.invoke(.lastUndoStep)
            }
        )
    }()
}

extension CollectionService: TestDependencyKey {
    public static let testValue = CollectionService()
}

extension DependencyValues {
    public var collectionService: CollectionService {
        get { self[CollectionService.self] }
        set { self[CollectionService.self] = newValue }
    }
}
