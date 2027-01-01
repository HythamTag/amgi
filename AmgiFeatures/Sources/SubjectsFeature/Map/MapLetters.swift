//
//  MapLetters.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting

/// Letters are a wish for a box or for the whole map. The words and formulas
/// in it have them, so a picture, a PDF and a copy look the same. What comes
/// into the box later gets them too.
extension MapLetters {
    static let steps = [0.7, 0.85, 1, 1.2, 1.45, 1.75]

    var textFont: Letters { font ?? .usual }

    /// The next larger or smaller one, or `nil` at the end.
    func scaled(isUp: Bool) -> Double? {
        isUp ? Self.steps.first { $0 > scale + 0.01 } : Self.steps.last { $0 < scale - 0.01 }
    }
}

extension MapPart {
    /// - Parameter isAll: also letters that someone chose for these words alone.
    mutating func wear(_ letters: MapLetters, isAll: Bool) {
        switch content {
        case .words(var text):
            let usual = TypedText()
            guard isAll || ((text.font == usual.font || text.font == Letters.usual) && text.size == usual.size) else { return }
            text.font = letters.textFont
            text.size = usual.size * letters.scale
            content = .words(text)
        case .formula:
            guard isAll || scale == nil, scale ?? 1 != letters.scale else { return }
            let factor = letters.scale / (scale ?? 1)
            size = CGSize(width: size.width * factor, height: size.height * factor)
            scale = letters.scale
        case .picture, .writing, .derivation: return
        }
    }
}

extension MindMap {
    func letters(of box: MapBox) -> MapLetters { box.letters ?? look.letters ?? MapLetters() }

    /// New words and formulas get the letters of their box.
    mutating func dress() {
        guard look.letters != nil || boxes.contains(where: { $0.letters != nil }) else { return }
        var all = boxes, isOther = false
        for number in all.indices {
            let letters = letters(of: all[number])
            guard letters != MapLetters() else { continue }
            for place in all[number].parts.indices { all[number].parts[place].wear(letters, isAll: false) }
            if all[number].parts != boxes[number].parts { isOther = true }
        }
        if isOther { setBoxes(all) }
    }

    /// - Parameter letters: `nil` as in the rest of the map.
    mutating func setLetters(_ letters: MapLetters?, of ids: Set<UUID>) {
        var all = boxes
        for number in all.indices where ids.contains(all[number].id) {
            all[number].letters = letters
            let new = self.letters(of: all[number])
            for place in all[number].parts.indices { all[number].parts[place].wear(new, isAll: true) }
        }
        setBoxes(all)
    }

    /// Only the side: words with a font of their own keep it.
    /// - Parameter side: `nil` as it fits the box.
    mutating func setSide(_ side: TextSide?, of ids: Set<UUID>) {
        var all = boxes
        for number in all.indices where ids.contains(all[number].id) {
            var new = letters(of: all[number])
            new.side = side
            all[number].letters = new == look.letters ?? MapLetters() ? nil : new
        }
        setBoxes(all)
    }

    mutating func setLettersOfAll(_ letters: MapLetters) {
        look.letters = letters == MapLetters() ? nil : letters
        setLetters(nil, of: Set(boxes.map(\.id)))
    }
}

extension MapModel {
    /// Of the chosen boxes, as far as they agree.
    var letters: MapLetters {
        let all = chosen.compactMap { map[$0] }.map(map.letters)
        guard var one = all.first else { return MapLetters() }
        if all.contains(where: { $0.font != one.font }) { one.font = nil }
        if all.contains(where: { $0.side != one.side }) { one.side = nil }
        return one
    }

    /// Where the words of the chosen boxes are, also when nobody chose it.
    var shownSide: TextSide? {
        let all = Set(chosen.compactMap { artist.boxes[$0]?.shownSide })
        return all.count == 1 ? all.first : nil
    }

    func setSide(_ side: TextSide?) {
        let ids = chosen
        change { $0.setSide(side, of: ids) }
    }

    func setFont(_ font: Letters) { changeLetters { $0.font = font } }

    func scaleLetters(isUp: Bool) { changeLetters { $0.scale = $0.scaled(isUp: isUp) ?? $0.scale } }

    /// Each box keeps what is not about this change.
    private func changeLetters(_ change: (inout MapLetters) -> Void) {
        let ids = chosen
        self.change { map in
            for id in ids {
                guard let box = map[id] else { continue }
                var letters = map.letters(of: box)
                change(&letters)
                map.setLetters(letters, of: [id])
            }
        }
        fit(ids)
    }

    func useLettersForAll() {
        let letters = letters
        change { $0.setLettersOfAll(letters) }
        fit(Set(map.boxes.map(\.id)))
    }

    func followLetters() {
        let ids = chosen
        change { $0.setLetters(nil, of: ids) }
        fit(ids)
    }
}
