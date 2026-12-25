//
//  TypedText+Look.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// How typed words look. The system font has other widths at every size, so
/// that a line would break at another place after a zoom. These two don't.
extension TypedText {
    private static func font(_ font: Font, size: CGFloat, isBold: Bool, isItalic: Bool) -> UIFont {
        let name = switch (font, isBold, isItalic) {
        case (.print, false, false): "HelveticaNeue"
        case (.print, true, false): "HelveticaNeue-Bold"
        case (.print, false, true): "HelveticaNeue-Italic"
        case (.print, true, true): "HelveticaNeue-BoldItalic"
        case (.hand, false, _): "Noteworthy-Light"
        case (.hand, true, _): "Noteworthy-Bold"
        }
        return UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: isBold ? .bold : .regular)
    }

    private static let headingFactor = 1.4

    /// For one stretch in a line. New letters get it too.
    func attributes(_ style: LineStyle, isBold: Bool = false, isItalic: Bool = false, scale: CGFloat, colour: UIColor) -> [NSAttributedString.Key: Any] {
        let isHeading = style == .heading
        let points = CGFloat(isHeading ? size * Self.headingFactor : size) * scale
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = font == .print ? 1.1 : 0.9
        if style.isList {
            let indent = CGFloat(size) * 1.5 * scale
            paragraph.headIndent = indent
            paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
        }
        var look: [NSAttributedString.Key: Any] = [
            .font: Self.font(font, size: points, isBold: isBold || isHeading, isItalic: isItalic),
            .foregroundColor: colour, .paragraphStyle: paragraph,
        ]
        // The font like handwriting has no italic letters.
        if isItalic, font == .hand { look[.obliqueness] = 0.2 }
        return look
    }

    /// With the signs of its lists, on paper that is `scale` times as large.
    func attributed(scale: CGFloat = 1, colour: UIColor) -> NSAttributedString {
        let whole = NSMutableAttributedString(string: "")
        for (number, (sign, line)) in zip(signs, lines).enumerated() {
            let usual = attributes(line.style, scale: scale, colour: colour)
            whole.append(NSAttributedString(string: sign, attributes: usual))
            for part in line.parts {
                whole.append(NSAttributedString(string: part.text, attributes: attributes(
                    line.style, isBold: part.isBold, isItalic: part.isItalic, scale: scale, colour: colour
                )))
            }
            if number < lines.count - 1 { whole.append(NSAttributedString(string: "\n", attributes: usual)) }
        }
        return whole
    }

    /// Reads back what someone typed or pasted. Only what this app can show
    /// stays of a pasted look.
    init(_ shown: NSAttributedString, like old: TypedText, scale: CGFloat) {
        self.init(font: old.font, size: old.size)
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
                  first.pointSize > CGFloat(size) * scale * 1.2 {
            line.style = .heading
        }
        shown.enumerateAttributes(in: text) { look, part, _ in
            let traits = (look[.font] as? UIFont)?.fontDescriptor.symbolicTraits ?? []
            line.parts.append(Stretch(
                text: (shown.string as NSString).substring(with: part),
                isBold: line.style != .heading && traits.contains(.traitBold),
                isItalic: traits.contains(.traitItalic) || look[.obliqueness] != nil
            ))
        }
        line.join()
        return line
    }

    /// How tall the lines are when they are `width` wide.
    func height(width: CGFloat) -> CGFloat {
        // An empty line has no height of its own.
        var filled = self
        if filled.lines.isEmpty { filled.lines = [Line()] }
        for number in filled.lines.indices where filled.lines[number].length == 0 {
            filled.lines[number].parts = [Stretch(text: " ")]
        }
        return filled.attributed(colour: .black).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        ).height.rounded(.up)
    }
}

extension PageItem {
    /// Between the edge of a box and its words.
    static let padding: CGFloat = 12

    /// As tall as its words. A sticky note can also be taller.
    func fitted() -> PageItem {
        guard let text else { return self }
        var new = self
        let needed = text.height(width: rect.width - 2 * Self.padding) + 2 * Self.padding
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
