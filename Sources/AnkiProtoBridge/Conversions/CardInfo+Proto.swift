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
            memory: proto.hasMemoryState ? Memory(proto.memoryState) : nil,
            retrievability: proto.hasFsrsRetrievability ? Double(proto.fsrsRetrievability) : nil,
            goal: proto.hasDesiredRetention ? Double(proto.desiredRetention) : nil,
            // The last of the 21 numbers of FSRS 6. A preset that never learned
            // its own has none, and follows the standard ones.
            decay: proto.fsrsParams.isEmpty ? 0.1542 : proto.fsrsParams.count > 20 ? Double(proto.fsrsParams[20]) : nil,
            history: proto.revlog.map(Review.init).sorted { $0.date > $1.date }
        )
    }
}

private extension CardInfo.Memory {
    init(_ proto: Anki_Cards_FsrsMemoryState) {
        self.init(stabilityDays: Double(proto.stability), difficulty: Double(proto.difficulty))
    }
}

private extension CardInfo.Review {
    init(_ proto: Anki_Stats_CardStatsResponse.StatsRevlogEntry) {
        self.init(
            date: Date(timeIntervalSince1970: TimeInterval(proto.time)),
            kind: Kind(proto.reviewKind),
            rating: Rating(rawValue: Int16(clamping: proto.buttonChosen)),
            interval: TimeInterval(proto.interval),
            taken: TimeInterval(proto.takenSecs),
            memory: proto.hasMemoryState ? CardInfo.Memory(proto.memoryState) : nil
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
