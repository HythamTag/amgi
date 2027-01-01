//
//  MapWritten.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting
import PencilKit

/// A line that was written in a box, on its way into it. What could not be
/// read stays as it was written.
struct MapWritten {
    enum Content {
        case text(TypedText.Line)
        case formula(tex: String, FormulaPicture)
        case writing
    }

    let id = UUID()
    var content: Content
    let strokes: [PKStroke]
    /// Formulas of the cards that it could be.
    var guesses: [String] = []
    /// The formula that stood before it is in it already.
    var hasBefore = false

    init(_ content: Content, strokes: [PKStroke]) {
        self.content = content
        self.strokes = strokes
    }

    @MainActor
    init(_ line: WrittenLine, strokes: [PKStroke], pictures: FormulaPage, folder: WritingFolder) async {
        self.init(.writing, strokes: strokes)
        guard !line.isUnsure else { return }
        if let tex = line.formula {
            if let picture = await pictures.picture(of: tex) { content = .formula(tex: tex, picture) }
        } else if let text = try? await TypedText.Line(line, pictures: pictures, folder: folder) {
            content = .text(text)
        }
    }

    /// When it can be the name of a box: words without a formula.
    var name: String? {
        guard case .text(let line) = content, line.style == .text, line.parts.allSatisfy({ $0.formula == nil }) else { return nil }
        let words = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }

    /// Someone wrote this, and did not draw it. In a sketch there are letters
    /// too, but most of its lines are none.
    static func isText(_ all: [MapWritten]) -> Bool {
        var clear = 0, signs = 0
        for one in all {
            switch one.content {
            case .formula: signs += 2
            case .text(let line): signs += line.text.count { $0.isLetter || $0.isNumber } + 2 * line.parts.count { $0.formula != nil }
            case .writing: continue
            }
            clear += one.strokes.count
        }
        return signs >= 2 && clear * 4 >= all.reduce(0) { $0 + $1.strokes.count } * 3
    }

    /// Whether the last row had no more room.
    func isFull(in room: ClosedRange<CGFloat>) -> Bool {
        guard case .text = content else { return false }
        let bounds = strokes.map(\.renderBounds), letter = InkLines.letterHeight(of: bounds)
        guard let low = bounds.map(\.maxY).max() else { return false }
        let end = bounds.filter { $0.maxY > low - letter * 1.5 }.map(\.maxX).max() ?? 0
        return end + letter * 1.5 > room.upperBound
    }

    /// Alone, in the place of the handwriting in `file`. `nil` when it could
    /// not be read either.
    func part(_ id: UUID, written file: String, in folder: WritingFolder) throws -> MapPart? {
        switch content {
        case .formula(let tex, let picture): try .formula(tex, picture, id: id, written: file, in: folder)
        case .text(let line): MapPart(id: id, .words(TypedText(lines: [line], font: .usual)), written: file)
        case .writing: nil
        }
    }

    static func file(_ strokes: [PKStroke], in folder: WritingFolder) throws -> String {
        try folder.addItemFile(PKDrawing(strokes: strokes).dataRepresentation(), kind: "writing", type: "ink")
    }

    /// The writing from the formula window.
    static func file(of tex: String, in folder: WritingFolder) -> String? {
        WrittenFormulas.shared.ink(of: tex).flatMap { try? file($0.strokes, in: folder) }
    }
}

extension MapBox {
    /// - Parameter isBeside: the first line was written beside the last one.
    /// - Parameter goesOn: the last line had no more room, so the first one
    ///   can be the same paragraph.
    mutating func add(
        _ made: [MapWritten], isBeside: Bool, goesOn: Bool, isWord: (String) -> Bool, font: Letters = .usual, in folder: WritingFolder
    ) throws {
        var rest = made[...]
        if let first = rest.first, try join(first, isBeside: isBeside, goesOn: goesOn, isWord: isWord, in: folder) { rest = rest.dropFirst() }
        while let first = rest.first {
            switch first.content {
            case .formula(let tex, let picture):
                parts.append(try .formula(tex, picture, written: MapWritten.file(first.strokes, in: folder), in: folder))
                rest = rest.dropFirst()
            case .text:
                // Lines of words below each other are one text.
                let run = rest.prefix { if case .text = $0.content { true } else { false } }
                let lines = run.compactMap { if case .text(let line) = $0.content { line } else { nil } }
                try add(lines, strokes: run.flatMap(\.strokes), font: font, in: folder)
                rest = rest.dropFirst(run.count)
            case .writing:
                // A tap can still turn it into a formula, so it stays alone.
                let isAsked = !first.guesses.isEmpty
                let run = isAsked ? rest.prefix(1) : rest.prefix { if case .writing = $0.content { $0.guesses.isEmpty } else { false } }
                parts.append(try MapPart(folding: PKDrawing(strokes: run.flatMap(\.strokes)), id: isAsked ? first.id : UUID(), in: folder))
                rest = rest.dropFirst(run.count)
            }
        }
    }

    private mutating func add(_ lines: [TypedText.Line], strokes: [PKStroke], font: Letters, in folder: WritingFolder) throws {
        guard let last = parts.last, case .words(var text) = last.content, last.written != nil else {
            parts.append(MapPart(.words(TypedText(lines: lines, font: font)), written: try MapWritten.file(strokes, in: folder)))
            return
        }
        text.lines += lines
        let written = try last.adding(strokes, in: folder)
        parts[parts.count - 1].content = .words(text)
        parts[parts.count - 1].written = written
    }

    /// Returns whether it became a part of the last line.
    private mutating func join(_ new: MapWritten, isBeside: Bool, goesOn: Bool, isWord: (String) -> Bool, in folder: WritingFolder) throws -> Bool {
        guard isBeside || goesOn, let last = parts.last else { return false }
        switch (last.content, new.content) {
        case (.words(var text), .text(let line)):
            guard var end = text.lines.popLast(), isBeside || (line.style == .text && line.text.first?.isLowercase == true) else { return false }
            let isBroken = !isBeside && end.text.hasSuffix("-") && end.parts.last?.formula == nil
            if isBroken, let before = end.text.dropLast().split(separator: " ").last, isWord(String(before) + String(line.text.prefix(while: \.isLetter))) {
                end.parts[end.parts.count - 1].text.removeLast()
            } else if !isBroken {
                end.parts.append(.init(text: " "))
            }
            end.parts += line.parts
            end.join()
            text.lines.append(end)
            parts[parts.count - 1].written = try last.adding(new.strokes, isBeside: isBeside, in: folder)
            parts[parts.count - 1].content = .words(text)
        case (.words(var text), .formula(let tex, let picture)) where isBeside:
            guard var end = text.lines.popLast() else { return false }
            let file = try folder.addItemFile(picture.data, kind: "formula", type: "pdf")
            end.parts += [.init(text: " "), .init(TypedText.Formula(tex: tex, file: file, size: picture.size, depth: picture.depth))]
            text.lines.append(end)
            parts[parts.count - 1].written = try last.adding(new.strokes, isBeside: true, in: folder)
            parts[parts.count - 1].content = .words(text)
        case (.formula, .formula(let tex, let picture)) where isBeside && new.hasBefore:
            let written = try last.adding(new.strokes, isBeside: true, in: folder)
            parts[parts.count - 1] = try .formula(tex, picture, id: last.id, written: written, in: folder)
        case (.formula, .text(let line)) where isBeside && new.hasBefore:
            // Words behind a formula: now it is a line of words with one in it.
            let written = try last.adding(new.strokes, isBeside: true, in: folder)
            parts[parts.count - 1] = MapPart(id: last.id, .words(TypedText(lines: [line])), written: written)
        default: return false
        }
        return true
    }
}

extension MapBox {
    /// The name of a map stays: files and lists show it.
    var nameIsWritten: Bool { parent != nil && written != nil && !title.isEmpty }

    /// With the handwriting of everything that was made from it, in its place.
    /// `nil` when nothing was.
    func asWritten(in folder: WritingFolder) -> MapBox? {
        var new = self
        new.parts = parts.map { part in
            guard part.open == nil, let hand = part.handwriting, !hand.isShown, let ink = part.handwriting(in: folder), !ink.strokes.isEmpty else { return part }
            return MapPart(id: part.id, .writing(file: hand.file), size: ink.bounds.size)
        }
        if nameIsWritten, let file = written, let ink = try? PKDrawing(data: Data(contentsOf: folder.url.appending(path: file))), !ink.strokes.isEmpty {
            var name = MapPart(.writing(file: file), size: ink.bounds.size)
            name.isName = true
            new.parts.insert(name, at: 0)
            (new.title, new.written) = ("", nil)
        }
        guard new != self else { return nil }
        new.keepsWriting = true
        return new
    }

    /// The file of a part that is still handwriting.
    func writing(_ part: UUID) -> String? {
        guard case .writing(let file)? = parts.first(where: { $0.id == part })?.content else { return nil }
        return file
    }
}

extension MapPart {
    static func formula(_ tex: String, _ picture: FormulaPicture, id: UUID = UUID(), written: String?, in folder: WritingFolder) throws -> MapPart {
        let file = try folder.addItemFile(picture.data, kind: "formula", type: "pdf")
        let size = CGSize(width: picture.size.width * FormulaPage.onPaper, height: picture.size.height * FormulaPage.onPaper)
        return MapPart(id: id, .formula(tex: tex, file: file), size: size, written: written)
    }

    /// The handwriting behind it, with more below or beside that.
    func adding(_ strokes: [PKStroke], isBeside: Bool = false, in folder: WritingFolder) throws -> String {
        guard let old = ink(in: folder) else { return try MapWritten.file(strokes, in: folder) }
        let new = PKDrawing(strokes: strokes), room = old.bounds
        let move = isBeside ? CGAffineTransform(translationX: room.maxX + 12 - new.bounds.minX, y: room.midY - new.bounds.midY)
            : CGAffineTransform(translationX: room.minX - new.bounds.minX, y: room.maxY + 14 - new.bounds.minY)
        return try MapWritten.file(old.strokes + new.transformed(using: move).strokes, in: folder)
    }

    /// Everything of the old line is still in it.
    func isLonger(than old: MapPart) -> Bool {
        switch (old.content, content) {
        case (.formula(let old, _), .formula(let new, _)): old != new && TeXSigns.isPart(old, of: new)
        case (.words(let old), .words(let new)): old.lines != new.lines && Self.isPart(old.plain, of: new.plain)
        default: false
        }
    }

    private static func isPart(_ words: String, of others: String) -> Bool {
        var rest = others.filter { !$0.isWhitespace }[...]
        return words.filter { !$0.isWhitespace }.allSatisfy { sign in
            guard let place = rest.firstIndex(of: sign) else { return false }
            rest = rest[rest.index(after: place)...]
            return true
        }
    }

    /// Its handwriting: what it shows, or what it was made from.
    var handwriting: (file: String, isShown: Bool)? {
        if case .writing(let file) = content { return (file, true) }
        return written.map { ($0, false) }
    }

    /// All of it as ink again, whatever it shows.
    func handwriting(in folder: WritingFolder) -> PKDrawing? {
        handwriting.flatMap { try? PKDrawing(data: Data(contentsOf: folder.url.appending(path: $0.file))) }
    }

    /// As someone wrote it.
    func ink(in folder: WritingFolder) -> PKDrawing? {
        written.flatMap { try? PKDrawing(data: Data(contentsOf: folder.url.appending(path: $0))) }
    }
}
