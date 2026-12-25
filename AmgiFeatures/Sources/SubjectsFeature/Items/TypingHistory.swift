//
//  TypingHistory.swift
//  SubjectsFeature
//

import Foundation

/// What the undo button takes back while someone types: a word is one step,
/// and so is a new style.
struct TypingHistory {
    struct Step: Equatable {
        var text: TypedText
        var cursor: Int
    }

    enum Change: Equatable {
        case letter, space, removal, other

        /// `text` replaces `length` characters.
        init(_ text: String, instead length: Int) {
            self = switch (text.count, length) {
            case (1, 0): text.allSatisfy(\.isWhitespace) ? .space : .letter
            case (0, 1): .removal
            default: .other
            }
        }
    }

    private var past: [Step] = []
    private var future: [Step] = []
    private var last: (change: Change, date: Date)?
    private static let most = 200

    /// `old` is what was there before the change.
    mutating func note(_ old: Step, _ change: Change, now: Date = .now) {
        future = []
        let goesOn = last.map { last in
            now.timeIntervalSince(last.date) < 2 && (change == last.change || (change == .space && last.change == .letter))
        } ?? false
        if change == .other || !goesOn {
            past.append(old)
            past.removeFirst(max(past.count - Self.most, 0))
        }
        last = (change, now)
    }

    mutating func undo(from now: Step) -> Step? { Self.go(from: now, &past, &future, &last) }
    mutating func redo(from now: Step) -> Step? { Self.go(from: now, &future, &past, &last) }

    private static func go(
        from now: Step, _ source: inout [Step], _ target: inout [Step], _ last: inout (change: Change, date: Date)?
    ) -> Step? {
        last = nil
        guard let step = source.popLast() else { return nil }
        target.append(now)
        return step
    }
}
