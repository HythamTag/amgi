//
//  MapDrafts.swift
//  SubjectsFeature
//

import Foundation
import Theme

/// A card that a box can become: its name is the question. Without a name the
/// box above it asks.
struct MapDraft: Identifiable, Hashable, Sendable {
    enum Answer: Hashable, Sendable {
        /// What is in the box.
        case content
        /// The names of the boxes below it.
        case branches([String])
    }

    let box: MapBox
    /// Empty when the name is still handwriting.
    let question: String
    let answer: Answer

    var id: UUID { box.id }

    var isList: Bool { if case .branches = answer { true } else { false } }

    /// The typed part of the answer.
    var words: String {
        switch answer {
        case .content: box.words.forCard
        case .branches(let names): names.map { "• \($0)" }.joined(separator: "\n")
        }
    }

    /// How it looks in a list, without the signs of a formula.
    var shownWords: String {
        switch answer {
        case .content: box.words.lines.map { $0.parts.map { $0.formula?.tex ?? $0.text }.joined() }.joined(separator: " ")
        case .branches(let names): names.joined(separator: ", ")
        }
    }
}

extension MindMap {
    /// Boxes without a card that could have one, in reading order.
    /// - Parameter ids: `nil` for the whole map.
    func drafts(in ids: Set<UUID>? = nil) -> [MapDraft] {
        let all = rows(all: true).map(\.box), families = families
        func plain(_ box: MapBox) -> String { box.title.trimmingCharacters(in: .whitespacesAndNewlines) }
        let names = Dictionary(grouping: all, by: { plain($0).lowercased() }).mapValues(\.count)
        return all.compactMap { box -> MapDraft? in
            guard ids?.contains(box.id) ?? true, box.cards.isEmpty else { return nil }
            var name = plain(box)
            guard !name.isEmpty || box.written != nil else {
                let above = self[box.parent].map(plain) ?? ""
                let same = (families[box.parent ?? box.id] ?? []).filter { plain($0).isEmpty && $0.written == nil && $0.parts.contains(where: \.isAnswer) }
                guard !above.isEmpty, let place = same.firstIndex(where: { $0.id == box.id }) else { return nil }
                return MapDraft(box: box, question: same.count == 1 ? above : L("\(above): point \(place + 1) of \(same.count)"), answer: .content)
            }
            // Two boxes with the name "Definition" would ask the same.
            if names[name.lowercased()] ?? 0 > 1, let above = self[box.parent].map(plain), !above.isEmpty { name = "\(above): \(name)" }
            if box.parts.contains(where: \.isAnswer) { return MapDraft(box: box, question: name, answer: .content) }
            let below = (families[box.id] ?? []).map(plain).filter { !$0.isEmpty }
            return below.count > 1 ? MapDraft(box: box, question: name, answer: .branches(below)) : nil
        }
    }
}

extension MapPart {
    /// Not words that someone began and never wrote, and not a derivation
    /// that lies in another document.
    var isAnswer: Bool {
        switch content {
        case .words(let text): !text.isEmpty
        case .derivation(_, _, let source): source == nil
        case .formula, .picture, .writing: true
        }
    }
}
