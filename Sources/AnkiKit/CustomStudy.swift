//
//  CustomStudy.swift
//  AnkiKit
//

/// Study beyond today's plan for a deck.
///
/// The first two raise today's limit of the deck itself. The others gather
/// cards in a temporary "Custom Study Session" deck, which the engine makes
/// the current deck; an older session is replaced.
public enum CustomStudy: Sendable, Hashable {
    case moreNew(Int)
    case moreReviews(Int)
    /// Cards answered "Again" in the last days.
    case forgotten(days: Int)
    /// Cards that become due in the next days. Reviewing them reschedules them.
    case ahead(days: Int)
    /// New cards added in the last days, without scheduling them.
    case previewNew(days: Int)
    /// Up to `limit` cards in random order, without scheduling them. With
    /// tags, only cards that have one of them.
    case cram(limit: Int, tags: [String])

    /// Whether this creates a session deck rather than raising a limit.
    public var createsSession: Bool {
        switch self {
        case .moreNew, .moreReviews: false
        case .forgotten, .ahead, .previewNew, .cram: true
        }
    }
}

/// Chosen cards to study in one go, whatever is planned for today.
public struct StudyRound: Sendable, Equatable {
    public enum Order: Sendable, CaseIterable {
        /// The one the cards were made in.
        case made
        case mixed
        /// What is most likely forgotten comes first, and what was never seen
        /// comes last.
        case weakest
    }

    public var cards: [CardID]
    /// `nil` for all of them.
    public var limit: Int?
    public var order: Order
    /// Off: the answers change nothing, and every card keeps its date.
    public var counts: Bool

    public init(cards: [CardID], limit: Int? = nil, order: Order = .made, counts: Bool = true) {
        self.cards = cards
        self.limit = limit
        self.order = order
        self.counts = counts
    }
}

/// What a deck still has to offer today beyond its limits.
public struct CustomStudyDefaults: Sendable, Hashable {
    public var availableNew: Int
    public var availableReviews: Int
    /// The tags used in the deck.
    public var tags: [String]

    public init(availableNew: Int = 0, availableReviews: Int = 0, tags: [String] = []) {
        self.availableNew = availableNew
        self.availableReviews = availableReviews
        self.tags = tags
    }
}

/// Why nothing is left to study in the current deck.
public struct StudyOutlook: Sendable, Hashable {
    /// Learning cards that come back later today, and when the next one does.
    public var learningCount: Int
    public var secondsUntilNextLearning: Int
    /// Cards kept back by today's limits.
    public var hasMoreNew: Bool
    public var hasMoreReviews: Bool
    public var hasBuried: Bool

    public init(
        learningCount: Int = 0, secondsUntilNextLearning: Int = 0,
        hasMoreNew: Bool = false, hasMoreReviews: Bool = false, hasBuried: Bool = false
    ) {
        self.learningCount = learningCount
        self.secondsUntilNextLearning = secondsUntilNextLearning
        self.hasMoreNew = hasMoreNew
        self.hasMoreReviews = hasMoreReviews
        self.hasBuried = hasBuried
    }
}
