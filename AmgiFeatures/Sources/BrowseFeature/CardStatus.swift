//
//  CardStatus.swift
//  BrowseFeature
//

import AnkiKit
import AppCore
import Foundation
import SwiftUI
import Theme

/// How well a card is known and when it comes back, in a few words.
struct CardStatus: Hashable {
    enum Level: Hashable {
        case new, learning, known, missed
    }

    /// A card that comes back after this many days is known. The engine calls
    /// it mature.
    static let knownDays = 21
    /// The same as in the search for often missed cards.
    static let manyMisses = 4

    let level: Level
    /// `nil` for a new card.
    let due: Date?
    let misses: Int
    /// The name of its own deck, also while another one has borrowed it.
    let deck: String
    /// The time between its last answer and its next one, in words.
    let gap: String?
    /// The chance to remember it now, from 0 to 1.
    let memory: Double?

    init(_ info: CardInfo) {
        due = info.due
        misses = info.lapses
        deck = DeckInfo.title(of: info.homeDeck ?? info.deck)
        // Below a day the engine only knows the length from the last answer.
        let length = info.intervalDays > 0 ? Double(info.intervalDays) * 86_400 : info.history.first?.interval ?? 0
        gap = info.due == nil || length <= 0 ? nil : Self.words(length)
        memory = info.due == nil ? nil : info.retrievability
        level = if info.due == nil {
            .new
        } else if info.lapses >= Self.manyMisses {
            .missed
        } else if info.intervalDays >= Self.knownDays {
            .known
        } else {
            .learning
        }
    }

    /// Of several cards of a note, the one that comes first.
    static func first(of infos: [CardInfo]) -> CardStatus? {
        infos.map(CardStatus.init).min { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
    }

    func text(isPaused: Bool, now: Date = .now, calendar: Calendar = .current) -> String {
        if isPaused { return L("Paused") }
        guard let due else { return L("New") }
        let day = Self.comesBack(due, now: now, calendar: calendar)
        return misses >= Self.manyMisses ? L("\(day), missed \(misses) times") : day
    }

    /// "10 min", "9 days": one unit is enough.
    static func words(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(
            .units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 1)
        )
    }

    /// The day alone, as short as it can be.
    static func day(_ due: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        return switch calendar.days(from: now, to: due) {
        case ...0: L("Today")
        case 1: L("Tomorrow")
        default: due.formatted(calendar.isDate(due, equalTo: now, toGranularity: .year) ? style : style.year())
        }
    }

    static func comesBack(_ due: Date, now: Date, calendar: Calendar) -> String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        switch calendar.days(from: now, to: due) {
        case ...0: return L("Today")
        case 1: return L("Comes back tomorrow")
        case 2...6: return L("Comes back \(due.formatted(style.weekday(.wide)))")
        default:
            let sameYear = calendar.isDate(due, equalTo: now, toGranularity: .year)
            return L("Comes back \(due.formatted(sameYear ? style.day().month(.wide) : style.day().month(.wide).year()))")
        }
    }
}

/// A small sign in front of a card. Its form says the same as its colour.
struct CardStatusSign: View {
    let status: CardStatus?
    let isPaused: Bool

    @Environment(\.palette) private var palette

    var body: some View {
        Image(systemName: symbol)
            .amgiFont(.micro)
            .foregroundStyle(color)
            .frame(width: 18)
            .accessibilityHidden(true)
    }

    private var symbol: String {
        if isPaused { return "pause.circle" }
        return switch status?.level {
        case .known: "checkmark.circle.fill"
        case .learning: "circle.lefthalf.filled"
        case .missed: "xmark.circle.fill"
        case .new, nil: "circle"
        }
    }

    private var color: Color {
        if isPaused { return palette.textSecondary }
        return switch status?.level {
        case .known: palette.positive
        case .learning: palette.warning
        case .missed: palette.danger
        case .new, nil: palette.textTertiary
        }
    }
}
