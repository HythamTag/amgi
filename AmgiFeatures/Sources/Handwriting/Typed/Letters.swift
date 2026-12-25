//
//  Letters.swift
//  Handwriting
//

import CoreText
package import Foundation
package import SwiftUI
import Theme
package import UIKit

/// The letters of typed words: some look like handwriting, and two are as
/// clear as print.
package enum Letters: String, Codable, CaseIterable, Identifiable, Sendable {
    case friendly, quick, round, architect, thin, soft, print, book

    package var id: String { rawValue }

    package static let handwritten: [Letters] = [.friendly, .quick, .round, .architect, .thin, .soft]
    package static let clear: [Letters] = [.print, .book]

    /// For words that were turned into type.
    package static var usual: Letters {
        UserDefaults.standard.string(forKey: ReaderSettings.Keys.letters).flatMap(Letters.init) ?? .friendly
    }

    package var label: String {
        switch self {
        case .friendly: L("Friendly")
        case .quick: L("Quick")
        case .round: L("Round")
        case .architect: L("Architect")
        case .thin: L("Thin")
        case .soft: L("Soft")
        case .print: L("Plain")
        case .book: L("Like a Book")
        }
    }

    package var isHandwritten: Bool { Self.handwritten.contains(self) }

    /// In `Resources/Fonts` of the app.
    private var file: String? {
        switch self {
        case .friendly: "PatrickHand-Regular.ttf"
        case .quick: "Caveat[wght].ttf"
        case .round: "Kalam-Regular.ttf"
        case .architect: "ArchitectsDaughter-Regular.ttf"
        case .thin: "ShadowsIntoLight.ttf"
        case .soft: "Handlee-Regular.ttf"
        case .print, .book: nil
        }
    }

    /// Some of these letters are small for their size.
    private var factor: CGFloat {
        switch self {
        case .quick: 1.25
        case .thin: 1.1
        case .friendly: 1.08
        default: 1
        }
    }

    package var lineHeight: CGFloat { isHandwritten ? 1 : 1.1 }

    // MARK: On the device

    /// The system font has other widths at every size, so that a line would
    /// break at another place after a zoom. These don't.
    package func font(size: CGFloat, isBold: Bool = false, isItalic: Bool = false) -> UIFont {
        let size = size * factor
        let base = descriptor.map { UIFont(descriptor: $0, size: size) } ?? .systemFont(ofSize: size)
        var traits = base.fontDescriptor.symbolicTraits
        if isBold { traits.insert(.traitBold) }
        if isItalic { traits.insert(.traitItalic) }
        guard isBold || isItalic, let styled = base.fontDescriptor.withSymbolicTraits(traits).map({ UIFont(descriptor: $0, size: size) }),
              // Letters without a bold kind stay what they are.
              styled.familyName == base.familyName else { return base }
        return styled
    }

    /// The same for a button or a label.
    package func label(size: CGFloat) -> Font { Font(font(size: size) as CTFont) }

    private var descriptor: UIFontDescriptor? {
        if let own = LettersFile.shared.descriptor(file) { return own }
        // Without the files of the app: letters that every iPad has.
        let names = switch self {
        case .print: ["HelveticaNeue"]
        case .book: ["STIXTwoText", "Palatino-Roman", "Georgia"]
        default: ["Noteworthy-Light"]
        }
        return names.lazy.compactMap { UIFont(name: $0, size: 12)?.fontDescriptor }.first
    }

    // MARK: On web pages

    var css: String {
        switch self {
        case .print: "'Helvetica Neue', sans-serif"
        case .book: "'STIX Two Text', Palatino, Georgia, serif"
        default: "'Amgi \(rawValue)', 'Noteworthy', cursive"
        }
    }

    /// In CSS pixels.
    func cssSize(_ size: CGFloat) -> String { "\(Double(size * factor))px" }

    static let fontFaces = allCases.compactMap { letters in
        letters.file.map { file in
            let address = file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "[]"))) ?? file
            return "@font-face { font-family: 'Amgi \(letters.rawValue)'; src: url('amgi-asset://assets/Fonts/\(address)'); }"
        }
    }.joined(separator: "\n")
}

/// Reads each font file once.
private final class LettersFile: Sendable {
    static let shared = LettersFile()

    /// Safe to use from every thread.
    private nonisolated(unsafe) let known = NSCache<NSString, UIFontDescriptor>()

    func descriptor(_ file: String?) -> UIFontDescriptor? {
        guard let file else { return nil }
        if let found = known.object(forKey: file as NSString) { return found }
        guard let url = Bundle.main.resourceURL?.appending(path: "Fonts/\(file)"),
              let all = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], let first = all.first else { return nil }
        let descriptor = first as UIFontDescriptor
        known.setObject(descriptor, forKey: file as NSString)
        return descriptor
    }
}
