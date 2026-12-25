//
//  CardInfo.swift
//  AnkiKit
//

public import Foundation

/// Everything the engine knows about one card: where it is, how it is
/// scheduled, and every answer it was given.
public struct CardInfo: Sendable, Hashable {
    public struct Review: Sendable, Hashable {
        public enum Kind: Sendable, Hashable {
            case learning, review, relearning, filtered, manual, rescheduled
        }

        public var date: Date
        public var kind: Kind
        /// `nil` for changes that were not an answer, such as a new due date.
        public var rating: Rating?
        /// The time until the card was due again.
        public var interval: TimeInterval
        public var taken: TimeInterval
        /// What FSRS remembered after the answer.
        public var memory: Memory?

        public init(date: Date, kind: Kind, rating: Rating?, interval: TimeInterval, taken: TimeInterval, memory: Memory? = nil) {
            self.date = date
            self.kind = kind
            self.rating = rating
            self.interval = interval
            self.taken = taken
            self.memory = memory
        }
    }

    /// What FSRS remembers about the card.
    public struct Memory: Sendable, Hashable {
        /// Days until the chance to remember the card has dropped to 90 %.
        public var stabilityDays: Double
        /// 1 is the easiest card, 10 the hardest.
        public var difficulty: Double

        public init(stabilityDays: Double, difficulty: Double) {
            self.stabilityDays = stabilityDays
            self.difficulty = difficulty
        }
    }

    public var deck: String
    /// Set while a filtered deck has borrowed the card.
    public var homeDeck: String?
    public var preset: String
    public var notetype: String
    public var template: String
    public var added: Date
    public var firstReview: Date?
    public var latestReview: Date?
    public var due: Date?
    /// The place in the queue of new cards.
    public var newPosition: Int?
    public var intervalDays: Int
    /// `nil` under FSRS, which does not use it.
    public var easePercent: Int?
    public var reviews: Int
    public var lapses: Int
    public var averageTime: TimeInterval
    public var totalTime: TimeInterval
    public var memory: Memory?
    /// The chance to remember the card now, from 0 to 1.
    public var retrievability: Double?
    /// The chance at which the card comes back, from 0 to 1.
    public var goal: Double?
    /// How fast the memory fades, one of the numbers FSRS learned. `nil` for
    /// numbers from before it was one.
    public var decay: Double?
    /// Newest first.
    public var history: [Review]

    public init(
        deck: String, homeDeck: String? = nil, preset: String = "", notetype: String = "",
        template: String = "", added: Date, firstReview: Date? = nil, latestReview: Date? = nil,
        due: Date? = nil, newPosition: Int? = nil, intervalDays: Int = 0, easePercent: Int? = nil,
        reviews: Int = 0, lapses: Int = 0, averageTime: TimeInterval = 0, totalTime: TimeInterval = 0,
        memory: Memory? = nil, retrievability: Double? = nil, goal: Double? = nil, decay: Double? = nil, history: [Review] = []
    ) {
        self.deck = deck
        self.homeDeck = homeDeck
        self.preset = preset
        self.notetype = notetype
        self.template = template
        self.added = added
        self.firstReview = firstReview
        self.latestReview = latestReview
        self.due = due
        self.newPosition = newPosition
        self.intervalDays = intervalDays
        self.easePercent = easePercent
        self.reviews = reviews
        self.lapses = lapses
        self.averageTime = averageTime
        self.totalTime = totalTime
        self.memory = memory
        self.retrievability = retrievability
        self.goal = goal
        self.decay = decay
        self.history = history
    }
}
