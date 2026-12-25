//
//  ComingLectures.swift
//  DecksFeature
//

package import AppCore

/// Lectures that are not here yet. Nobody knows their topics, so this is a
/// guess: how many, how often, and how many cards each will have. A plan until
/// the exam keeps room for them.
package struct ComingLectures: Codable, Equatable, Sendable {
    /// For the cards of lectures that are here, until these cards are made.
    package struct Room: Codable, Equatable, Sendable {
        var cards: Int
        /// The cards in the deck when the lecture came.
        var before: Int
        var since: StudyDay

        /// After that no more cards are expected.
        static let days = 14
    }

    /// The last lecture should be here so many days before the last new card.
    private static let toLearn = 7
    package static let usualCards = 100

    package var left: Int
    /// From one lecture to the next. `nil` when it changes.
    package var weeks: Int?
    /// About when the next one comes.
    package var next: StudyDay
    /// In one lecture.
    package var cards: Int
    /// Only cards that are here count for the number of new cards a day. It
    /// is lower at first and higher later.
    package var waits: Bool
    package private(set) var room: Room?
    /// The files that are no news.
    package var known: Set<String>

    package init(
        left: Int = 0, weeks: Int? = 1, next: StudyDay = .today().adding(7), cards: Int = ComingLectures.usualCards,
        waits: Bool = false, known: Set<String> = []
    ) {
        self.left = left
        self.weeks = weeks
        self.next = next
        self.cards = cards
        self.waits = waits
        self.known = known
    }

    private enum CodingKeys: CodingKey { case left, weeks, next, cards, waits, room, known }

    /// Never fails: it lies in a file with other things that must stay.
    package init(from decoder: any Decoder) throws {
        self.init()
        guard let values = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        left = (try? values.decode(Int.self, forKey: .left)) ?? 0
        weeks = try? values.decode(Int.self, forKey: .weeks)
        next = (try? values.decode(StudyDay.self, forKey: .next)) ?? next
        cards = (try? values.decode(Int.self, forKey: .cards)) ?? cards
        waits = (try? values.decode(Bool.self, forKey: .waits)) ?? false
        room = try? values.decode(Room.self, forKey: .room)
        known = (try? values.decode(Set<String>.self, forKey: .known)) ?? []
    }

    package func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(left, forKey: .left)
        try values.encodeIfPresent(weeks, forKey: .weeks)
        try values.encode(next, forKey: .next)
        try values.encode(cards, forKey: .cards)
        try values.encode(waits, forKey: .waits)
        try values.encodeIfPresent(room, forKey: .room)
        try values.encode(known.sorted(), forKey: .known)
    }

    // MARK: Days

    /// About when they come, counted from today.
    /// - Parameter end: the first day without new cards.
    package func days(from today: StudyDay = .today(), until end: Int) -> [Int] {
        guard left > 0 else { return [] }
        let last = max(1, end - Self.toLearn)
        guard let weeks else { return (1...left).map { max(1, last * $0 / left) } }
        // A lecture that is late can come any day now.
        let first = min(max(1, today.days(to: next)), last)
        // A guess that goes beyond the exam: they come more often, then.
        let step = left > 1 ? min(Double(weeks * 7), Double(last - first) / Double(left - 1)) : 0
        return (0..<left).map { first + Int(Double($0) * step) }
    }

    /// Cards that will still be made for lectures that are here.
    /// - Parameter total: the cards in the deck now.
    package func openRoom(on today: StudyDay = .today(), total: Int) -> Int {
        guard let room, room.since.days(to: today) < Room.days else { return 0 }
        return max(0, room.cards - max(0, total - room.before))
    }

    /// Everything that the plan keeps room for.
    func arrivals(from today: StudyDay, until end: Int, total: Int) -> [NewLecture] {
        let open = openRoom(on: today, total: total)
        let here = open > 0 ? [NewLecture(day: 1, cards: open)] : []
        return here + (cards > 0 ? days(from: today, until: end).map { NewLecture(day: $0, cards: cards) } : [])
    }

    // MARK: Changes

    /// One of them is here.
    /// - Parameters:
    ///   - file: its PDF.
    ///   - getsCards: cards will be made for it, so its room stays.
    package mutating func arrive(_ file: String, getsCards: Bool, total: Int, today: StudyDay = .today()) {
        let open = openRoom(on: today, total: total) + (getsCards ? cards : 0)
        room = open > 0 ? Room(cards: open, before: total, since: today) : nil
        left = max(0, left - 1)
        known.insert(file)
        guard let weeks else { return }
        // A few days early or late do not move the ones after it.
        next = (abs(today.days(to: next)) <= 3 ? next : today).adding(weeks * 7)
    }

    /// A file has another name now.
    package mutating func rename(_ old: String, to new: String) {
        if known.remove(old) != nil { known.insert(new) }
    }
}

/// New cards that come later.
struct NewLecture: Equatable, Sendable {
    /// Counted from today.
    let day: Int
    let cards: Int
}
