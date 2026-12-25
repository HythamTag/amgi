//
//  PaperPrint.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Theme
import UIKit

/// Everything that is printed on a sheet, in the coordinates of `PaperLayout`.
/// The screen, a picture and a PDF all draw the same list.
struct PaperPrint: Equatable, Sendable {
    struct Line: Equatable, Sendable {
        var from: CGPoint
        var to: CGPoint
        var ink: PaperInk
    }

    struct Word: Equatable, Sendable {
        var text: String
        /// The top left corner.
        var at: CGPoint
        var size: CGFloat = 20
        var ink = PaperInk.word
    }

    /// A sheet of A4 is 210 mm wide.
    static let millimetre = PaperLayout.pageWidth / 210

    private(set) var lines: [Line] = []
    private(set) var dots: [CGPoint] = []
    private(set) var words: [Word] = []

    private let size: CGSize
    private let step: CGFloat
    /// A board has far more lines than a picture of a part of it.
    private let part: CGRect

    /// `part` leaves out lines and dots beside it.
    init(_ paper: Paper, size: CGSize, part: CGRect? = nil) {
        self.size = size
        self.part = (part ?? .infinite).intersection(CGRect(origin: .zero, size: size))
        step = max(CGFloat(paper.distance), 1) * Self.millimetre
        addPattern(paper.pattern)
        if let template = paper.template { add(template) }
    }

    // MARK: Patterns

    private mutating func addPattern(_ pattern: PaperPattern) {
        switch pattern {
        case .empty: break
        case .lines: addRows(step, .line)
        case .margin:
            addRows(step, .line)
            let left = 25 * Self.millimetre
            addColumn(left, .margin)
        case .squares:
            addRows(step, .line)
            addColumns(step, .line)
        case .smallSquares:
            addRows(step / 2, .fine)
            addColumns(step / 2, .fine)
            addRows(step, .line)
            addColumns(step, .line)
        case .dots:
            let columns = columns(step)
            for y in rows(step) { dots += columns.map { CGPoint(x: $0, y: y) } }
        }
    }

    /// Multiples of `step` between the two edges and near the part.
    private static func places(_ step: CGFloat, below end: CGFloat, from low: CGFloat, to high: CGFloat) -> [CGFloat] {
        guard step > 0, end > step else { return [] }
        let first = max(Int((low / step).rounded(.down)), 1), last = min(Int((high / step).rounded(.up)), Int((end / step).rounded(.up)))
        guard first <= last else { return [] }
        // The last one would lie on the edge itself.
        return (first...last).map { CGFloat($0) * step }.filter { $0 < end - 0.5 }
    }

    private func rows(_ step: CGFloat) -> [CGFloat] { Self.places(step, below: size.height, from: part.minY, to: part.maxY) }
    private func columns(_ step: CGFloat) -> [CGFloat] { Self.places(step, below: size.width, from: part.minX, to: part.maxX) }

    private mutating func addRows(_ step: CGFloat, _ ink: PaperInk) {
        for y in rows(step) { addRow(y, ink) }
    }

    private mutating func addColumns(_ step: CGFloat, _ ink: PaperInk) {
        for x in columns(step) { addColumn(x, ink) }
    }

    private mutating func addRow(_ y: CGFloat, _ ink: PaperInk, from left: CGFloat = 0, to right: CGFloat? = nil) {
        lines.append(Line(from: CGPoint(x: left, y: y), to: CGPoint(x: right ?? size.width, y: y), ink: ink))
    }

    private mutating func addColumn(_ x: CGFloat, _ ink: PaperInk, from top: CGFloat = 0, to bottom: CGFloat? = nil) {
        lines.append(Line(from: CGPoint(x: x, y: top), to: CGPoint(x: x, y: bottom ?? size.height), ink: ink))
    }

    private mutating func addWord(
        _ text: String, x: CGFloat, y: CGFloat, size: CGFloat = 20, _ ink: PaperInk = .word
    ) {
        words.append(Word(text: text, at: CGPoint(x: x, y: y), size: size, ink: ink))
    }

    // MARK: Templates

    /// The frame of a template lies on the lines of the pattern.
    private func onLine(_ y: CGFloat) -> CGFloat { max((y / step).rounded(), 1) * step }

    private mutating func add(_ template: PageTemplate) {
        switch template {
        case .cornell: addCornell()
        case .proof: addProof()
        case .formulas: addFormulas()
        case .algorithm: addAlgorithm()
        case .exam: addExam()
        case .mistakes: addMistakes()
        case .compare: addCompare()
        case .week: addWeek()
        }
    }

    private mutating func addCornell() {
        let top = onLine(110), end = onLine(size.height - 260), left = CGFloat(280)
        addRow(top, .strong)
        addRow(end, .strong)
        addColumn(left, .strong, from: top, to: end)
        addWord(L("Topic"), x: 24, y: 20)
        addWord(L("Questions"), x: 24, y: top + 8)
        addWord(L("Notes"), x: left + 24, y: top + 8)
        addWord(L("In my words"), x: 24, y: end + 8)
    }

    private mutating func addProof() {
        let top = onLine(180), end = onLine(size.height - 190), why = CGFloat(720)
        addWord(L("I want to show"), x: 24, y: 20)
        addRow(top, .strong)
        let count = 8, height = (end - top) / CGFloat(count)
        for number in 1...count {
            let y = top + CGFloat(number - 1) * height
            addWord("\(number)", x: 28, y: y + height / 2 - 18, size: 28, .strong)
            addWord(L("Why?"), x: why + 20, y: y + 10)
            if number > 1 { addRow(y, .line) }
        }
        addColumn(why, .line, from: top, to: end)
        addRow(end, .strong)
        addWord(L("So"), x: 24, y: end + 10)
    }

    private mutating func addFormulas() {
        let rows = max(Int((size.height / 236).rounded()), 1), height = size.height / CGFloat(rows)
        for row in 0..<rows {
            let y = CGFloat(row) * height
            if row > 0 { addRow(y, .strong) }
            addWord(L("Name"), x: 24, y: y + 12)
            addWord(L("Name"), x: size.width / 2 + 24, y: y + 12)
        }
        addColumn(size.width / 2, .strong)
    }

    private mutating func addAlgorithm() {
        let input = onLine(200), output = onLine(size.height - 240)
        addWord(L("Input"), x: 24, y: 20)
        addRow(input, .strong)
        addWord(L("Steps"), x: 24, y: input + 8)
        addColumn(130, .margin, from: input, to: output)
        addRow(output, .strong)
        addWord(L("Output"), x: 24, y: output + 8)
    }

    private mutating func addExam() {
        let right = size.width - 130
        addColumn(right, .margin)
        addWord(L("Points"), x: right + 20, y: 20)
        addWord(L("Task"), x: 24, y: 20)
    }

    private mutating func addMistakes() {
        let top = CGFloat(76), third = size.width / 3
        addWord(L("Wrong"), x: 24, y: 24, size: 24, .wrong)
        addWord(L("Right"), x: third + 24, y: 24, size: 24, .right)
        addWord(L("Why"), x: 2 * third + 24, y: 24, size: 24)
        addColumn(third, .strong)
        addColumn(2 * third, .strong)
        addRow(top, .strong)
        let rows = max(Int(((size.height - top) / 220).rounded()), 1), height = (size.height - top) / CGFloat(rows)
        for row in 1..<max(rows, 2) where row < rows { addRow(top + CGFloat(row) * height, .strong) }
    }

    private mutating func addCompare() {
        let top = onLine(100)
        addWord("A", x: size.width / 4 - 12, y: top - 46, size: 32)
        addWord("B", x: size.width * 3 / 4 - 12, y: top - 46, size: 32)
        addRow(top, .strong)
        addColumn(size.width / 2, .strong)
    }

    private mutating func addWeek() {
        let days = [L("Mon"), L("Tue"), L("Wed"), L("Thu"), L("Fri"), L("Sat"), L("Sun")]
        let height = size.height / CGFloat(days.count)
        for (number, day) in days.enumerated() {
            let y = CGFloat(number) * height
            if number > 0 { addRow(y, .strong) }
            addWord(day, x: 24, y: y + 16, size: 24)
        }
        addColumn(120, .strong)
    }
}

// MARK: Drawing

extension PaperPrint {
    /// Needs a current UIKit context for the words.
    func draw(in context: CGContext, on tint: PaperTint, visible: CGRect) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(tint.color.cgColor)
        context.fill(visible)

        let near = visible.insetBy(dx: -2, dy: -2)
        let byInk = Dictionary(grouping: lines.filter { $0.isIn(near) }, by: \.ink)
        for ink in PaperInk.allCases {
            guard let lines = byInk[ink] else { continue }
            let path = CGMutablePath()
            for line in lines {
                path.move(to: line.from)
                path.addLine(to: line.to)
            }
            context.setStrokeColor(tint.color(of: ink).cgColor)
            context.setLineWidth(ink == .strong || ink == .margin ? 2 : 1.3)
            context.addPath(path)
            context.strokePath()
        }

        context.setFillColor(tint.color(of: .strong).cgColor)
        for dot in dots where near.contains(dot) {
            context.fillEllipse(in: CGRect(x: dot.x - 1.6, y: dot.y - 1.6, width: 3.2, height: 3.2))
        }

        for word in words where word.at.y < near.maxY && word.at.y + word.size * 1.4 > near.minY {
            word.text.draw(at: word.at, withAttributes: [
                .font: UIFont.systemFont(ofSize: word.size, weight: .medium), .foregroundColor: tint.color(of: word.ink),
            ])
        }
    }
}

private extension PaperPrint.Line {
    /// Lines only run along the edges of the sheet.
    func isIn(_ rect: CGRect) -> Bool {
        from.x <= rect.maxX && to.x >= rect.minX && from.y <= rect.maxY && to.y >= rect.minY
    }
}
