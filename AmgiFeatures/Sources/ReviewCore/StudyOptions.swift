//
//  StudyOptions.swift
//  ReviewCore
//

public import AnkiKit

/// The part of a deck's preset that the study screen itself has to follow.
/// Everything else in a preset is the scheduler's business.
public struct StudyOptions: Sendable, Equatable {
    public var showsTimer = false
    public var stopsTimerOnAnswer = false
    /// Time beyond this is not counted as study.
    public var maxAnswerSeconds = 60
    public var playsAudioAutomatically = true
    /// Whether replaying on the answer side starts with the question's audio.
    public var replaysQuestionWithAnswer = true

    /// After how many misses a card deserves a second look. 0 means never.
    public var missLimit = 8

    public init() {}

    public init(_ preset: DeckConfig) {
        showsTimer = preset.config.showTimer
        stopsTimerOnAnswer = preset.config.stopTimerOnAnswer
        // 0 can only come from a preset another program wrote.
        if preset.config.capAnswerTimeToSecs > 0 { maxAnswerSeconds = preset.config.capAnswerTimeToSecs }
        playsAudioAutomatically = !preset.config.disableAutoplay
        missLimit = max(0, preset.config.leechThreshold)
        replaysQuestionWithAnswer = !preset.config.skipQuestionWhenReplayingAnswer
    }
}
