//
//  WritingChangeText.swift
//  SubjectsFeature
//

import Foundation
import Theme

extension WritingChange {
    /// "Before you wrote on page 13 and added 2 pages". Two are enough.
    /// - Parameter index: knows what an own page of a PDF is called.
    static func text(_ changes: [WritingChange], isBoard: Bool, in index: WritingIndex = WritingIndex()) -> String {
        let words = changes.prefix(2).map { $0.words(isBoard: isBoard) { index.name(of: $0) } }
        guard let first = words.first else { return "" }
        return words.count > 1 ? L("Before you \(first) and \(words[1])") : L("Before you \(first)")
    }

    private func words(isBoard: Bool, _ name: (Int) -> String) -> String {
        switch self {
        case .addedBoxes(let count): L("added \(count) boxes")
        case .deletedBoxes(let count): L("deleted \(count) boxes")
        case .changedMap: L("changed the map")
        case .addedPages(let count): L("added \(count) pages")
        case .deletedPages(let count): L("deleted \(count) pages")
        case .wrote(let pages):
            isBoard ? L("wrote something") : pages.count > 1 ? L("wrote on \(pages.count) pages") : L("wrote on page \(name(pages[0]))")
        case .erased(let pages):
            isBoard ? L("erased something") : pages.count > 1 ? L("erased on \(pages.count) pages") : L("erased on page \(name(pages[0]))")
        case .rewrote(let pages):
            isBoard || pages.count > 1 ? L("changed the writing") : L("changed the writing on page \(name(pages[0]))")
        case .put(let pages):
            isBoard || pages.count > 1 ? L("put new things on it") : L("put something on page \(name(pages[0]))")
        case .took(let pages):
            isBoard || pages.count > 1 ? L("took things off it") : L("took something off page \(name(pages[0]))")
        case .changed(let pages):
            isBoard || pages.count > 1 ? L("moved or changed things") : L("moved or changed something on page \(name(pages[0]))")
        case .marked(let pages):
            isBoard || pages.count > 1 ? L("marked something") : L("marked something on page \(name(pages[0]))")
        case .somethingSmall: L("changed something small")
        }
    }
}
