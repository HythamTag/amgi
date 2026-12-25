//
//  WritingChangeText.swift
//  SubjectsFeature
//

import Foundation
import Theme

extension WritingChange {
    /// "Before you wrote on page 13 and added 2 pages". Two are enough.
    static func text(_ changes: [WritingChange], isBoard: Bool) -> String {
        let words = changes.prefix(2).map { $0.words(isBoard: isBoard) }
        guard let first = words.first else { return "" }
        return words.count > 1 ? L("Before you \(first) and \(words[1])") : L("Before you \(first)")
    }

    private func words(isBoard: Bool) -> String {
        switch self {
        case .addedBoxes(let count): L("added \(count) boxes")
        case .deletedBoxes(let count): L("deleted \(count) boxes")
        case .changedMap: L("changed the map")
        case .addedPages(let count): L("added \(count) pages")
        case .deletedPages(let count): L("deleted \(count) pages")
        case .wrote(let pages):
            isBoard ? L("wrote something") : pages.count > 1 ? L("wrote on \(pages.count) pages") : L("wrote on page \(pages[0] + 1)")
        case .erased(let pages):
            isBoard ? L("erased something") : pages.count > 1 ? L("erased on \(pages.count) pages") : L("erased on page \(pages[0] + 1)")
        case .rewrote(let pages):
            isBoard || pages.count > 1 ? L("changed the writing") : L("changed the writing on page \(pages[0] + 1)")
        case .put(let pages):
            isBoard || pages.count > 1 ? L("put new things on it") : L("put something on page \(pages[0] + 1)")
        case .took(let pages):
            isBoard || pages.count > 1 ? L("took things off it") : L("took something off page \(pages[0] + 1)")
        case .changed(let pages):
            isBoard || pages.count > 1 ? L("moved or changed things") : L("moved or changed something on page \(pages[0] + 1)")
        case .marked(let pages):
            isBoard || pages.count > 1 ? L("marked something") : L("marked something on page \(pages[0] + 1)")
        case .somethingSmall: L("changed something small")
        }
    }
}
