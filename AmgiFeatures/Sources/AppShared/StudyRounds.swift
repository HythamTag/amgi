//
//  StudyRounds.swift
//  AppShared
//

public import AnkiKit
public import Dependencies
public import Observation

/// Tells where a round of cards was started that it is over: whoever studied
/// the cards of a slide wants to go on with the slide.
@Observable @MainActor
public final class StudyRounds {
    /// The last one that ended, once nothing covers the screen any more.
    public private(set) var ended: DeckID?
    /// Goes up with every end, also when the same deck was studied twice.
    public private(set) var count = 0

    public nonisolated init() {}

    public func end(_ round: DeckID) {
        ended = round
        count += 1
    }
}

private enum StudyRoundsKey: DependencyKey {
    static let liveValue = StudyRounds()
    static let testValue = StudyRounds()
}

extension DependencyValues {
    public var studyRounds: StudyRounds {
        get { self[StudyRoundsKey.self] }
        set { self[StudyRoundsKey.self] = newValue }
    }
}
