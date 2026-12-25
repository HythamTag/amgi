//
//  CheckedCards.swift
//  BrowseFeature
//

import AnkiKit
import AppCore
import Foundation

/// Which cards someone has read and found good. Only on this iPad: it is no
/// part of the cards, and nothing of it reaches other apps.
struct CheckedCards: Sendable {
    let file: URL

    static var live: CheckedCards {
        CheckedCards(file: AccountStore.profileDirectory(for: ProfileScope.current()).appendingPathComponent("checked-cards.json"))
    }

    func load() -> Set<NoteID> {
        guard let data = try? Data(contentsOf: file), let ids = try? JSONDecoder().decode([Int64].self, from: data) else { return [] }
        return Set(ids.map { NoteID($0) })
    }

    func save(_ ids: Set<NoteID>) throws {
        try JSONEncoder().encode(ids.map(\.rawValue).sorted()).write(to: file, options: .atomic)
    }
}

/// The way through a list of cards, one after the other.
struct CheckRound: Equatable {
    private(set) var ids: [NoteID]
    private(set) var index = 0
    private(set) var checked: Set<NoteID>

    /// Begins with the first card that was not checked yet.
    init(_ ids: [NoteID], checked: Set<NoteID>) {
        self.ids = ids
        self.checked = checked
        index = ids.firstIndex { !checked.contains($0) } ?? ids.count
    }

    /// `nil` behind the last one.
    var current: NoteID? { ids.indices.contains(index) ? ids[index] : nil }
    var checkedCount: Int { ids.count(where: checked.contains) }
    var isFinished: Bool { !ids.isEmpty && checkedCount == ids.count }
    var hasPrevious: Bool { index > 0 }
    var hasNext: Bool { index < ids.count }

    mutating func back() { index = max(index - 1, 0) }

    mutating func forward() { index = min(index + 1, ids.count) }

    /// Good, and on to the next one that needs a look.
    mutating func check() {
        guard let current else { return }
        checked.insert(current)
        index = ids[index...].firstIndex { !checked.contains($0) } ?? ids.count
    }

    /// The card was deleted: the next one takes its place.
    mutating func drop(_ id: NoteID) {
        guard let place = ids.firstIndex(of: id) else { return }
        ids.remove(at: place)
        checked.remove(id)
        if place < index { index -= 1 }
    }

    /// A deleted card is back.
    mutating func putBack(_ id: NoteID, at place: Int) {
        ids.insert(id, at: min(place, ids.count))
        index = min(place, ids.count - 1)
    }

    /// To those that were passed without an answer.
    mutating func toOpenOnes() { index = ids.firstIndex { !checked.contains($0) } ?? ids.count }

    mutating func again() {
        checked.subtract(ids)
        index = 0
    }
}
