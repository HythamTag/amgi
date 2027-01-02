//
//  TypedText+Look.swift
//  SubjectsFeature
//

import Handwriting
import Theme
import UIKit

/// What typed words are drawn with.
struct TypedLook {
    /// How many times as large as on paper.
    var scale: CGFloat = 1
    var colour = UIColor.black
    /// How wide the words are on paper.
    var width: CGFloat
    /// With the pictures of the formulas. Without it they only take their
    /// place.
    var folder: URL?
    /// For each point of a formula.
    var pixels: CGFloat = 4
}

/// How typed words look.
extension TypedText {
    private static let headingFactor = 1.4
    private static let codeLineFactor = 0.85
    /// For letters that have no bold or slanted ones.
    private static let boldStroke = -3.0, slant = 0.2

    /// Point size of monospaced code/table lines at the given body size.
    static func codePointSize(for size: Double, scale: CGFloat = 1) -> CGFloat {
        CGFloat(size * Self.codeLineFactor) * scale
    }

    /// For one stretch in a line. New letters get it too.
    func attributes(
        _ style: LineStyle, depth: Int = 0, isBold: Bool = false, isItalic: Bool = false, isCode: Bool = false, link: String? = nil,
        _ look: TypedLook
    ) -> [NSAttributedString.Key: Any] {
        let isHeading = style == .heading
        let points = CGFloat(isHeading ? size * Self.headingFactor : size) * look.scale
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = font.lineHeight
        if !style.isList { paragraph.alignment = side.alignment }
        if style.isList {
            let indent = CGFloat(size) * 1.5 * look.scale * CGFloat(depth + 1)
            paragraph.headIndent = indent
            paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
        } else if style == .quote {
            let indent = CGFloat(size) * 1.2 * look.scale * CGFloat(max(depth, 1))
            paragraph.firstLineHeadIndent = indent
            paragraph.headIndent = indent
            paragraph.paragraphSpacingBefore = CGFloat(size) * 0.3 * look.scale
        }
        let code = isCode || style == .code
        let codeSize = style == .code ? Self.codePointSize(for: size, scale: look.scale) : points
        let font = code
            ? UIFont.monospacedSystemFont(ofSize: codeSize, weight: isBold ? .bold : .regular)
            : font.font(size: points, isBold: isBold || isHeading, isItalic: isItalic)
        var all: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: look.colour, .paragraphStyle: paragraph]
        if let link, let safe = AnswerText.safeLink(link), let url = URL(string: safe) { all[.link] = url }
        let traits = font.fontDescriptor.symbolicTraits
        if !code, (isBold || isHeading), !traits.contains(.traitBold) { all[.strokeWidth] = Self.boldStroke }
        if !code, isItalic, !traits.contains(.traitItalic) { all[.obliqueness] = Self.slant }
        return all
    }

    static func isBold(_ look: [NSAttributedString.Key: Any]) -> Bool {
        (look[.font] as? UIFont)?.fontDescriptor.symbolicTraits.contains(.traitBold) == true || look[.strokeWidth] != nil
    }

    static func isItalic(_ look: [NSAttributedString.Key: Any]) -> Bool {
        (look[.font] as? UIFont)?.fontDescriptor.symbolicTraits.contains(.traitItalic) == true || look[.obliqueness] != nil
    }

    static func isCode(_ look: [NSAttributedString.Key: Any]) -> Bool {
        (look[.font] as? UIFont)?.fontDescriptor.symbolicTraits.contains(.traitMonoSpace) == true
    }

    private struct StyleKey: Hashable {
        var style: LineStyle
        var depth: Int
        var isBold: Bool
        var isItalic: Bool
        var isCode: Bool
        var link: String?
    }

    /// With the signs of its lists.
    func attributed(_ look: TypedLook) -> NSAttributedString {
        attributed(look, signs: signs)
    }

    /// With precomputed list signs so a slice of a long text keeps its list numbers.
    func attributed(_ look: TypedLook, signs: [String]) -> NSAttributedString {
        let whole = NSMutableAttributedString(string: "")
        var cached: [StyleKey: [NSAttributedString.Key: Any]] = [:]
        func styleAttributes(
            _ style: LineStyle, depth: Int, isBold: Bool = false, isItalic: Bool = false, isCode: Bool = false, link: String? = nil
        ) -> [NSAttributedString.Key: Any] {
            let key = StyleKey(style: style, depth: depth, isBold: isBold, isItalic: isItalic, isCode: isCode, link: link)
            if let existing = cached[key] { return existing }
            let made = attributes(style, depth: depth, isBold: isBold, isItalic: isItalic, isCode: isCode, link: link, look)
            cached[key] = made
            return made
        }
        for (number, (sign, line)) in zip(signs, lines).enumerated() {
            let usual = styleAttributes(line.style, depth: line.depth)
            if !sign.isEmpty { whole.append(NSAttributedString(string: sign, attributes: usual)) }
            for part in line.parts {
                var all = styleAttributes(
                    line.style, depth: line.depth, isBold: part.isBold, isItalic: part.isItalic,
                    isCode: part.isCode, link: part.link
                )
                if let formula = part.formula { all[.attachment] = FormulaAttachment(formula, size: size, look: look) }
                whole.append(NSAttributedString(string: part.text, attributes: all))
            }
            if number < lines.count - 1 { whole.append(NSAttributedString(string: "\n", attributes: usual)) }
        }
        return whole
    }

    /// Reads back what someone typed or pasted. Only what this app can show
    /// stays of a pasted look.
    init(_ shown: NSAttributedString, like old: TypedText, scale: CGFloat) {
        self.init(font: old.font, size: old.size)
        side = old.side
        let whole = shown.string as NSString
        var start = 0
        while true {
            let rest = NSRange(location: start, length: whole.length - start)
            let end = whole.range(of: "\n", range: rest).location
            let range = NSRange(location: start, length: (end == NSNotFound ? whole.length : end) - start)
            lines.append(line(in: shown, range, scale: scale))
            guard end != NSNotFound else { return }
            start = end + 1
        }
    }

    private func line(in shown: NSAttributedString, _ range: NSRange, scale: CGFloat) -> Line {
        var line = Line(), text = range
        if let sign = Self.sign(of: shown.attributedSubstring(from: range).string) {
            line.style = sign.style
            text = NSRange(location: range.location + sign.length, length: range.length - sign.length)
        } else if range.length > 0, let first = shown.attribute(.font, at: range.location, effectiveRange: nil) as? UIFont,
                  first.pointSize > font.font(size: CGFloat(size) * scale).pointSize * 1.2 {
            line.style = .heading
        } else if range.length > 0 {
            let attributes = shown.attributes(at: range.location, effectiveRange: nil)
            if let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle {
                let unit = CGFloat(size) * 1.2 * scale
                if paragraph.firstLineHeadIndent >= unit, unit > 0 {
                    line.style = .quote
                    line.depth = max(1, Int((paragraph.firstLineHeadIndent / unit).rounded()))
                } else if Self.isCode(attributes) {
                    line.style = .code
                }
            } else if Self.isCode(attributes) {
                line.style = .code
            }
        }
        shown.enumerateAttributes(in: text) { look, part, _ in
            var stretch: Stretch
            if let formula = (look[.attachment] as? FormulaAttachment)?.formula {
                stretch = Stretch(formula)
            } else {
                // Other things that came with pasted words can't be shown.
                stretch = Stretch(text: (shown.string as NSString).substring(with: part).replacing(Stretch.formulaSign, with: ""))
            }
            stretch.isBold = line.style != .heading && Self.isBold(look)
            stretch.isItalic = Self.isItalic(look)
            stretch.isCode = Self.isCode(look)
            stretch.link = (look[.link] as? URL)?.absoluteString
            line.parts.append(stretch)
        }
        line.join()
        return line
    }

    func with(_ side: TextSide) -> TypedText {
        var new = self
        new.side = side
        return new
    }

    /// As someone chose it for the words before.
    func looking(like old: TypedText?) -> TypedText {
        guard let old else { return self }
        var new = self
        (new.font, new.size, new.side) = (old.font, old.size, old.side)
        return new
    }

    /// Of the longest line, without a break.
    var width: CGFloat {
        let widest = CGFloat(4000)
        return with(.left).attributed(TypedLook(width: widest)).boundingRect(
            with: CGSize(width: widest, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        ).width.rounded(.up) + 1
    }

    /// How tall the lines are when they are `width` wide.
    func height(width: CGFloat) -> CGFloat {
        // An empty line has no height of its own.
        var filled = with(.left)
        if filled.lines.isEmpty { filled.lines = [Line()] }
        for number in filled.lines.indices where filled.lines[number].length == 0 {
            filled.lines[number].parts = [Stretch(text: " ")]
        }
        return filled.attributed(TypedLook(width: width)).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        ).height.rounded(.up)
    }
}

extension PageItem {
    /// Between the edge of a box and its words.
    static let padding: CGFloat = 12

    var wordsWidth: CGFloat { max(rect.width - 2 * Self.padding, 1) }

    /// As tall as its words. A sticky note can also be taller.
    func fitted() -> PageItem {
        guard let text else { return self }
        var new = self
        let needed = text.height(width: wordsWidth) + 2 * Self.padding
        if case .note = content { new.rect.size.height = max(needed, rect.height) } else { new.rect.size.height = needed }
        return new
    }

    var noteTint: PaperTint? {
        guard case .note = content else { return nil }
        return colour.map(PaperTint.init(hex:)) ?? .yellowNote
    }

    /// On a sticky note the paper is the note itself.
    func wordColour(on paper: PaperTint) -> UIColor {
        (noteTint ?? paper).color(of: noteTint == nil ? colour.flatMap(WordTint.init(rawValue:)) ?? .black : .black)
    }
}
