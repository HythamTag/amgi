//
//  CardTime.swift
//  DecksFeature
//

package import AnkiKit

/// How long cards take, from the answers of the last 30 days.
package enum CardTime {
    /// `nil` when there are too few answers to say.
    package static func minutes(for cards: Int, reviews: ReviewCountsAndTimes) -> Int? {
        guard cards > 0, let seconds = secondsPerCard(reviews) else { return nil }
        return max(1, Int((Double(cards) * seconds / 60).rounded()))
    }

    package static func secondsPerCard(_ reviews: ReviewCountsAndTimes) -> Double? {
        let days = -29...0
        let answers = days.reduce(0) { $0 + (reviews.count[$1]?.all ?? 0) }
        let milliseconds = days.reduce(0) { $0 + (reviews.time[$1]?.all ?? 0) }
        guard answers >= 20, milliseconds > 0 else { return nil }
        return Double(milliseconds) / Double(answers) / 1000
    }
}

extension ReviewCountsAndTimes.Reviews {
    package var all: Int { learn + relearn + young + mature + filtered }
}
