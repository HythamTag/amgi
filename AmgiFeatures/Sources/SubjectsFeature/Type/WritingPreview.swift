//
//  WritingPreview.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting
import Observation
import PencilKit
import Theme
import UIKit

/// How the app reads the equation that someone just wrote, right below it. It
/// comes when the pen rests for a moment, before anything becomes type: until
/// then a wrong sign is changed with a tap, or written again.
@Observable @MainActor
final class WritingPreview {
    /// One equation.
    struct Row: Equatable {
        var line: ReadLine
        var image: UIImage
        /// Of the signs in the picture.
        var places: [Int: CGRect]
    }

    struct Shown: Equatable {
        let id = UUID()
        var page: Int
        /// Around the writing, on the page.
        var area: CGRect
        var marks: Set<PKStroke.Mark>
        var rows: [Row]
        /// Some sign is not clear, or a part was not read.
        var isAsking: Bool

        static func == (a: Shown, b: Shown) -> Bool { a.id == b.id }
    }

    struct Sign: Equatable {
        var row: Int, place: Int
    }

    /// What lies at a point of the preview.
    enum Hit: Equatable {
        case sign(Sign), choice(String), nothing
    }

    private(set) var shown: Shown?
    /// The sign that someone tapped.
    private(set) var open: Sign? {
        didSet {
            // Nothing becomes type while someone chooses.
            if open != nil { if tools?.holder == nil { tools?.holder = self } } else if tools?.holder === self { tools?.holder = nil }
        }
    }
    /// How often someone chose a sign.
    @ObservationIgnored private(set) var changes = 0
    /// Accepts the current reading as type, even when the reader was unsure.
    @ObservationIgnored var onAccept: ((_ page: Int, _ marks: Set<PKStroke.Mark>) -> Void)?
    /// Lines as they were read. With the same ink they are not read again.
    @ObservationIgnored var known: [ReadLine] = []
    @ObservationIgnored private(set) var fixes = SignFixes()
    @ObservationIgnored weak var tools: WritingTools?
    /// Someone chose a sign, so the writing on this page is read again.
    @ObservationIgnored var onChange: ((_ page: Int) -> Void)?
    /// Set by the view: what is at a point of the page, and `nil` beside it.
    @ObservationIgnored var hit: ((CGPoint) -> Hit?)?
    @ObservationIgnored private var since = Date.distantPast
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var dismissed: [Int: Set<Set<PKStroke.Mark>>] = [:]
    @ObservationIgnored private var penCame = Date.distantPast
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// A finger that also draws leaves a dot, and that comes as a second touch.
    @ObservationIgnored private var lastTouch: (point: CGPoint, page: Int, time: Date)?
    @ObservationIgnored private let learned: LearnedStore
    @ObservationIgnored private let defaults: UserDefaults

    /// More equations at once would cover the page.
    private static let most = 3
    /// Of the wait before writing becomes type. Then this iPad has a look.
    static let start = 0.5
    /// The signs are this large for letters of the size `FormulaPage.size`.
    static let factor: CGFloat = 0.82
    /// Longer than a tap of the pencil.
    private static let tap: TimeInterval = 0.3
    private static let hintKey = "handwriting.previewHint"

    init(defaults: UserDefaults = .standard, learned: LearnedStore = .shared) {
        self.defaults = defaults
        self.learned = learned
    }

    var isOn: Bool { defaults.object(forKey: ReaderSettings.Keys.preview) as? Bool ?? true }
    var canAccept: Bool { shown != nil && onAccept != nil }

    /// One short line for whoever sees it for the first time.
    var needsHint: Bool { !defaults.bool(forKey: Self.hintKey) }

    var openSign: ReadSign? {
        guard let open, let rows = shown?.rows, rows.indices.contains(open.row), rows[open.row].line.signs.indices.contains(open.place) else { return nil }
        return rows[open.row].line.signs[open.place]
    }

    /// What it is now, and then what else it could be.
    var choices: [String] { openSign.map { [$0.text] + $0.choices.prefix(7) } ?? [] }

    // MARK: Showing

    /// The same signs again change nothing. Only equations are shown: anyone
    /// sees at once whether words are right.
    /// - Parameters:
    ///   - marks: of the writing on the page.
    ///   - area: around it.
    ///   - isWriting: in a box people write. Elsewhere it can be a sketch.
    func show(_ lines: [ReadLine], marks: Set<PKStroke.Mark>, area: CGRect, on page: Int, with pictures: FormulaPage, isWriting: Bool = false) async {
        let lines = Array(lines.filter { $0.kind == .formula && Self.isEquation($0, isWriting: isWriting) }.suffix(Self.most))
        let isUnsure = lines.contains { $0.isUnsure || $0.missesInk }
        let hasCardMatch: Bool
        if ReaderSettings.suggestsCardFormulas && isUnsure {
            let formulas = KnownFormulaStore.shared.formulas
            hasCardMatch = !lines.allSatisfy { $0.guesses(among: formulas).isEmpty }
        } else {
            hasCardMatch = false
        }
        // When it looks like formulas of the cards, those are the question.
        guard isOn, !lines.isEmpty, !hasCardMatch else { return hide() }
        guard !keepsInk(marks, on: page) else { return }
        if let shown, shown.page == page, shown.marks == marks, shown.rows.map(\.line.signs) == lines.map(\.signs) { return }
        asked += 1
        let mine = asked
        var rows: [Row] = []
        for line in lines {
            guard let made = await pictures.picture(of: line.signs), let image = made.picture.image(factor: Self.factor) else { continue }
            let places = made.places.mapValues { $0.applying(CGAffineTransform(scaleX: Self.factor, y: Self.factor)) }
            rows.append(Row(line: line, image: image, places: places))
        }
        // Someone wrote on, or something newer was read.
        guard mine == asked, !Task.isCancelled else { return }
        guard !rows.isEmpty else { return hide() }
        leaving?.cancel()
        open = nil
        since = .now
        shown = Shown(page: page, area: area, marks: marks, rows: rows, isAsking: isUnsure)
    }

    /// In a sketch the reader finds signs too, but it is sure of few of them.
    static func isEquation(_ line: ReadLine, isWriting: Bool) -> Bool {
        let signs = line.signs.filter(\.isVisible), unsure = signs.count(where: \.isUnsure)
        guard isWriting else { return signs.count > 1 && unsure == 0 && !line.missesInk }
        return !signs.isEmpty && unsure <= max(1, signs.count / 3)
    }

    func hide() {
        asked += 1
        leaving?.cancel()
        if open != nil { open = nil }
        if shown != nil { shown = nil }
    }

    func dismiss() {
        if let shown { dismissed[shown.page, default: []].insert(shown.marks) }
        hide()
    }

    func accept() {
        guard let shown, let onAccept else { return }
        hide()
        onAccept(shown.page, shown.marks)
    }

    func keepsInk(_ marks: Set<PKStroke.Mark>, on page: Int) -> Bool {
        dismissed[page]?.contains(marks) == true
    }

    /// This writing is type now.
    func hide(about marks: Set<PKStroke.Mark>) {
        if let shown, shown.marks.isSubset(of: marks) { hide() }
    }

    /// Whether a sign of this writing still has to be chosen. Until then it
    /// stays writing, and the preview says why.
    func isAsking(about marks: Set<PKStroke.Mark>) -> Bool { shown.map { $0.isAsking && $0.marks.isSubset(of: marks) } == true }

    /// Comes back when someone had the time to look at it.
    func isSeen() async {
        while !Task.isCancelled, shown != nil {
            let left = open == nil ? min(ReaderSettings.wait(defaults), 2) - Date.now.timeIntervalSince(since) : 0.15
            guard left > 0 else { return }
            try? await Task.sleep(for: .seconds(max(left, 0.03)))
        }
    }

    // MARK: The pen and the finger

    /// A touch as short as a tap can be for a sign in it. Everything longer is
    /// more writing, and then it is in the way.
    func penCameDown() {
        penCame = .now
        leave(after: Self.tap)
    }

    func penWentUp() { leave(after: Date.now.timeIntervalSince(penCame) < Self.tap ? Self.tap + 0.1 : 0) }

    private func leave(after wait: TimeInterval) {
        leaving?.cancel()
        // What is still being read is old now.
        asked += 1
        guard shown != nil else { return }
        guard wait > 0 else { return hide() }
        leaving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { self?.hide() }
        }
    }

    /// Its writing is gone, for example by "Undo".
    func inkChanged(_ ink: PKDrawing, on page: Int) {
        guard let shown, shown.page == page, !shown.marks.isSubset(of: ink.strokes.map(\.mark)) else { return }
        hide()
    }

    func covers(_ point: CGPoint, on page: Int) -> Bool { isHeard(point, on: page) || shown?.page == page && hit?(point) != nil }

    private func isHeard(_ point: CGPoint, on page: Int) -> Bool {
        lastTouch.map { $0.page == page && Date.now.timeIntervalSince($0.time) < 0.6 && hypot($0.point.x - point.x, $0.point.y - point.y) < 16 } == true
    }

    /// - Returns: `false` for a touch beside it. That one means something else,
    ///   and the preview goes.
    func touch(at point: CGPoint, on page: Int) -> Bool {
        if isHeard(point, on: page) {
            leaving?.cancel()
            return true
        }
        guard let shown else { return false }
        guard shown.page == page, let found = hit?(point) else {
            hide()
            return false
        }
        leaving?.cancel()
        lastTouch = (point, page, .now)
        switch found {
        case .sign(let sign):
            open = open == sign ? nil : sign
            if needsHint { defaults.set(true, forKey: Self.hintKey) }
        case .choice(let text): choose(text)
        case .nothing: open = nil
        }
        return true
    }

    func choose(_ text: String) {
        guard let shown, let open, let old = openSign else { return }
        var line = shown.rows[open.row].line
        // The first one says that it is right as it is.
        guard text != old.text || old.isUnsure else { return self.open = nil }
        guard let new = fixes.choose(text, at: open.place, in: line) else { return self.open = nil }
        if text != old.text, ReaderSettings.learns {
            line.read = line.signs
            line.signs = new.signs
            try? learned.learn(from: line)
        }
        changes += 1
        self.open = nil
        onChange?(shown.page)
    }
}

private extension FormulaPicture {
    /// For the screen.
    @MainActor
    func image(factor: CGFloat) -> UIImage? {
        guard let provider = CGDataProvider(data: data as CFData), let page = CGPDFDocument(provider)?.page(at: 1) else { return nil }
        let box = page.getBoxRect(.mediaBox), size = CGSize(width: size.width * factor, height: size.height * factor)
        guard box.width > 0, box.height > 0, size.width > 0, size.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let context = context.cgContext
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: size.width / box.width, y: -size.height / box.height)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.drawPDFPage(page)
        }
    }
}
