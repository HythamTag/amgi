//
//  CardInfo+Proto.swift
//  AnkiProtoBridge
//

package import AnkiKit
package import AnkiProto
import Foundation

extension CardInfo: BridgeDecodable {
    package typealias Proto = Anki_Stats_CardStatsResponse

    package init(_ proto: Anki_Stats_CardStatsResponse) {
        self.init(
            deck: proto.deck,
            homeDeck: proto.hasOriginalDeck ? proto.originalDeck : nil,
            preset: proto.preset,
            notetype: proto.notetype,
            template: proto.cardType,
            added: Date(timeIntervalSince1970: TimeInterval(proto.added)),
            firstReview: proto.hasFirstReview ? Date(timeIntervalSince1970: TimeInterval(proto.firstReview)) : nil,
            latestReview: proto.hasLatestReview ? Date(timeIntervalSince1970: TimeInterval(proto.latestReview)) : nil,
            due: proto.hasDueDate ? Date(timeIntervalSince1970: TimeInterval(proto.dueDate)) : nil,
            newPosition: proto.hasDuePosition ? Int(proto.duePosition) : nil,
            intervalDays: Int(proto.interval),
            // Per mille; 0 for a card that was never graded.
            easePercent: proto.ease > 0 && !proto.hasMemoryState ? Int(proto.ease) / 10 : nil,
            reviews: Int(proto.reviews),
            lapses: Int(proto.lapses),
            averageTime: TimeInterval(proto.averageSecs),
            totalTime: TimeInterval(proto.totalSecs),
            memory: proto.hasMemoryState
                ? Memory(
                    stabilityDays: Double(proto.memoryState.stability),
                    difficulty: Double(proto.memoryState.difficulty)
                )
                : nil,
            retrievability: proto.hasFsrsRetrievability ? Double(proto.fsrsRetrievability) : nil,
            history: proto.revlog.map(Review.init).sorted { $0.date > $1.date }
        )
    }
}

private extension CardInfo.Review {
    init(_ proto: Anki_Stats_CardStatsResponse.StatsRevlogEntry) {
        self.init(
            date: Date(timeIntervalSince1970: TimeInterval(proto.time)),
            kind: Kind(proto.reviewKind),
            rating: Rating(rawValue: Int16(clamping: proto.buttonChosen)),
            interval: TimeInterval(proto.interval),
            taken: TimeInterval(proto.takenSecs)
        )
    }
}

private extension CardInfo.Review.Kind {
    init(_ proto: Anki_Stats_RevlogEntry.ReviewKind) {
        self = switch proto {
        case .learning: .learning
        case .review: .review
        case .relearning: .relearning
        case .filtered: .filtered
        case .manual: .manual
        case .rescheduled: .rescheduled
        case .UNRECOGNIZED: .review
        }
    }
}
