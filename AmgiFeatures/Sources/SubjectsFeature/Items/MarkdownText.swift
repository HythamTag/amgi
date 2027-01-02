//
//  MarkdownText.swift
//  SubjectsFeature
//

import Foundation
import Handwriting

/// Markdown from another app, as typed words on a page.
@MainActor
enum MarkdownText {
    /// Whether the words have any Markdown to show. Plain text stays as it was
    /// typed, with its empty lines.
    static func isRich(_ source: String) -> Bool { isRich(AnswerText(source)) }

    static func isRich(_ answer: AnswerText) -> Bool {
        answer.lines.contains { line in
            if line.start != .line || line.depth > 0 { return true }
            return line.pieces.contains { piece in
                switch piece {
                case .words: return false
                case .styled, .formula, .link: return true
                }
            }
        }
    }

    static func hasFormula(_ answer: AnswerText) -> Bool {
        answer.lines.contains { line in
            line.pieces.contains { piece in
                if case .formula = piece { return true }
                return false
            }
        }
    }

    static func typed(_ source: String, pictures: FormulaPage?, folder: WritingFolder?) async -> TypedText {
        let answer = AnswerText(source)
        guard isRich(answer) else { return TypedText(plain: source) }
        return await typed(answer, pictures: pictures, folder: folder)
    }

    static func typed(_ answer: AnswerText, pictures: FormulaPage?, folder: WritingFolder?) async -> TypedText {
        var text = TypedText()
        for line in answer.lines {
            var new = TypedText.Line(style: style(of: line.start), depth: line.depth)
            for piece in line.pieces {
                switch piece {
                case .words(let words):
                    new.parts.append(.init(text: words))
                case .styled(let words, let bold, let italic, let code):
                    new.parts.append(.init(text: words, isBold: bold, isItalic: italic, isCode: code))
                case .link(let label, let destination):
                    new.parts.append(.init(text: label, link: AnswerText.safeLink(destination)))
                case .formula(let tex):
                    if let pictures, let folder, let picture = await pictures.picture(of: tex),
                       let file = try? folder.addItemFile(picture.data, kind: "formula", type: "pdf") {
                        new.parts.append(.init(TypedText.Formula(tex: tex, file: file, size: picture.size, depth: picture.depth)))
                    } else {
                        // A formula that can't be drawn still shows its TeX.
                        let raw = line.start == .formula ? "\\[\(tex)\\]" : "\\(\(tex)\\)"
                        new.parts.append(.init(text: raw))
                    }
                }
            }
            new.join()
            text.lines.append(new)
        }
        return text
    }

    private static func style(of start: AnswerText.Start) -> TypedText.LineStyle {
        switch start {
        case .line, .formula: .text
        case .bullet: .bullet
        case .number: .number
        case .heading: .heading
        case .quote: .quote
        case .code: .code
        }
    }
}
