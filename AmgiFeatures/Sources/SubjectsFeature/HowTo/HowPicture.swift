//
//  HowPicture.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import SwiftUI
import Theme

/// Draws one thing the app can do. It stands still, or plays over and over.
struct HowPicture: View {
    let topic: HowTo
    var isMoving = false

    @State private var start = Date.now
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    /// One round, with a rest at its end.
    private static let seconds = 6.0

    var body: some View {
        let isStill = !isMoving || AmgiMotion.prefersReducedMotion
        TimelineView(.animation(minimumInterval: 1 / 30, paused: isStill)) { timeline in
            let round = max(timeline.date.timeIntervalSince(start), 0).truncatingRemainder(dividingBy: Self.seconds)
            let time = isStill ? topic.still : min(round / (Self.seconds * 0.8), 1)
            Canvas { context, size in
                let scale = min(size.width / HowScene.size.width, size.height / HowScene.size.height)
                context.translateBy(x: (size.width - HowScene.size.width * scale) / 2, y: (size.height - HowScene.size.height * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                HowScene(palette: palette, scheme: colorScheme, time: time).draw(topic, in: context)
            }
        }
        .accessibilityHidden(true)
    }
}

private extension HowTo {
    /// The moment that says the most.
    var still: Double {
        switch self {
        case .add: 0.52
        case .ask: 0.9
        case .loop: 0.5
        case .hands: 0.62
        case .cover: 0.4
        case .type: 0.45
        case .pen: 0.4
        default: 1
        }
    }
}

/// All pictures at one moment. `time` goes from 0 to 1.
private struct HowScene {
    static let size = CGSize(width: 320, height: 150)

    let palette: Palette
    let scheme: ColorScheme
    let time: Double

    func draw(_ topic: HowTo, in context: GraphicsContext) {
        switch topic {
        case .add: add(context)
        case .study: study(context)
        case .ask: ask(context)
        case .loop: loop(context)
        case .hands: hands(context)
        case .beside: beside(context)
        case .watch: watch(context)
        case .cover: cover(context)
        case .map: map(context)
        case .pen: pen(context)
        case .type: type(context)
        case .times: times(context)
        case .exam: exam(context)
        case .search: search(context)
        }
    }

    // MARK: Tools

    /// How far it is between two moments, soft at both ends.
    private func part(_ from: Double, _ to: Double) -> Double {
        let x = min(max((time - from) / (to - from), 0), 1)
        return x * x * (3 - 2 * x)
    }

    private func box(_ rect: CGRect, _ context: GraphicsContext, radius: CGFloat = 8, fill: Color? = nil, line: Color? = nil, width: CGFloat = 1.5) {
        let path = Path(roundedRect: rect, cornerRadius: radius)
        if let fill { context.fill(path, with: .color(fill)) }
        if let line { context.stroke(path, with: .color(line), lineWidth: width) }
    }

    /// Grey lines that stand for words.
    private func words(_ rect: CGRect, lines: Int, _ context: GraphicsContext) {
        for line in 0..<lines {
            let width = line == lines - 1 ? rect.width * 0.6 : rect.width
            let bar = CGRect(x: rect.minX, y: rect.minY + CGFloat(line) * 14, width: width, height: 5)
            box(bar, context, radius: 2.5, fill: palette.border)
        }
    }

    private func pen(_ path: Path, _ amount: Double, _ context: GraphicsContext, _ color: Color, width: CGFloat = 2.5) {
        guard amount > 0 else { return }
        context.stroke(path.trimmedPath(from: 0, to: amount), with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func text(_ text: String, at place: CGPoint, size: CGFloat, _ color: Color, _ context: GraphicsContext, letters: Letters = .print, anchor: UnitPoint = .center) {
        context.draw(Text(verbatim: text).font(letters.label(size: size)).foregroundStyle(color), at: place, anchor: anchor)
    }

    /// Writing that comes from left to right.
    private func handwriting(_ words: String, at place: CGPoint, size: CGFloat, _ amount: Double, _ color: Color, _ context: GraphicsContext) {
        guard amount > 0 else { return }
        var context = context
        context.clip(to: Path(CGRect(x: place.x, y: place.y - size, width: 240 * amount, height: size * 2)))
        text(words, at: place, size: size, color, context, letters: .friendly, anchor: .leading)
    }

    private func faded(_ amount: Double, _ context: GraphicsContext) -> GraphicsContext {
        var context = context
        context.opacity = min(max(amount, 0), 1)
        return context
    }

    private var ink: Color { FolderTint.blue.color(in: scheme) }

    // MARK: Pictures

    /// A slide with a loop around its formula.
    private func circled(_ context: GraphicsContext) {
        box(CGRect(x: 10, y: 10, width: 180, height: 130), context, fill: palette.surfaceElevated, line: palette.border)
        words(CGRect(x: 26, y: 26, width: 148, height: 20), lines: 2, context)
        text("v(s) = E[ G | s ]", at: CGPoint(x: 100, y: 82), size: 17, palette.textPrimary, context, letters: .book)
        words(CGRect(x: 26, y: 116, width: 110, height: 6), lines: 1, context)
        var around = Path()
        around.move(to: CGPoint(x: 46, y: 66))
        around.addCurve(to: CGPoint(x: 168, y: 84), control1: CGPoint(x: 96, y: 52), control2: CGPoint(x: 170, y: 56))
        around.addCurve(to: CGPoint(x: 44, y: 66), control1: CGPoint(x: 166, y: 112), control2: CGPoint(x: 12, y: 112))
        pen(around, part(0.05, 0.35), context, palette.accent)
    }

    /// A PDF goes from another app into a folder.
    private func add(_ context: GraphicsContext) {
        let window = CGRect(x: 10, y: 12, width: 140, height: 126), book = CGRect(x: 222, y: 24, width: 78, height: 102)
        box(window, context, radius: 10, fill: palette.surface, line: palette.border)
        let share = CGPoint(x: window.maxX - 18, y: window.minY + 15)
        context.draw(Text(Image(systemName: "square.and.arrow.up")).font(Letters.print.label(size: 13)).foregroundStyle(palette.accent), at: share)
        box(CGRect(x: window.minX + 12, y: window.minY + 12, width: 70, height: 6), context, radius: 3, fill: palette.border)
        // The finger that taps it.
        let tap = part(0.06, 0.16) * (1 - part(0.24, 0.32))
        faded(tap * 0.5, context).fill(Path(ellipseIn: CGRect(x: share.x - 12, y: share.y - 12, width: 24, height: 24)), with: .color(palette.accent))
        let grown = 1 + 0.06 * part(0.7, 0.78) * (1 - part(0.8, 0.9)), blue = FolderTint.blue.color(in: scheme)
        let cover = book.insetBy(dx: book.width * (1 - grown) / 2, dy: book.height * (1 - grown) / 2)
        box(cover, context, radius: 7, fill: blue)
        box(CGRect(x: cover.minX, y: cover.minY, width: 8, height: cover.height), context, radius: 3, fill: palette.textPrimary.opacity(0.25))
        // It is on its way, and gets smaller where it goes in.
        let way = part(0.3, 0.72), size = CGSize(width: 74 - 28 * way, height: 92 - 34 * way)
        let from = CGPoint(x: window.minX + 24, y: window.minY + 28), to = CGPoint(x: book.midX + 3 - size.width / 2, y: book.midY - size.height / 2)
        let sheet = CGRect(origin: CGPoint(x: from.x + (to.x - from.x) * way, y: from.y + (to.y - from.y) * way - 22 * sin(way * .pi)), size: size)
        box(sheet, context, radius: 4, fill: palette.surfaceElevated, line: palette.border)
        box(CGRect(x: sheet.minX + 8, y: sheet.minY + 9, width: sheet.width * 0.5, height: 6), context, radius: 3, fill: blue)
        words(CGRect(x: sheet.minX + 8, y: sheet.minY + 25, width: sheet.width - 16, height: 40), lines: way < 0.5 ? 4 : 2, context)
    }

    /// A lecture, and one list with everything about it.
    private func study(_ context: GraphicsContext) {
        let slide = CGRect(x: 14, y: 32, width: 112, height: 86), list = CGRect(x: 154, y: 10, width: 152, height: 130)
        box(slide, context, fill: palette.surfaceElevated, line: palette.border)
        box(CGRect(x: slide.minX + 12, y: slide.minY + 12, width: 60, height: 8), context, radius: 4, fill: ink)
        words(CGRect(x: slide.minX + 12, y: slide.minY + 34, width: 88, height: 40), lines: 3, context)
        box(list, context, radius: 10, fill: palette.surfaceElevated, line: palette.accent)
        for (number, symbol) in ["book", "play.rectangle", "rectangle.stack", "doc.text"].enumerated() {
            let from = 0.08 + Double(number) * 0.19, come = part(from, from + 0.18), row = faded(come, context)
            let y = list.minY + 20 + CGFloat(number) * 30, x = slide.midX + (list.minX + 22 - slide.midX) * come
            row.draw(Text(Image(systemName: symbol)).font(Letters.print.label(size: 14)).foregroundStyle(palette.accent), at: CGPoint(x: x, y: y))
            box(CGRect(x: list.minX + 42, y: y - 3, width: [84, 66, 92, 58][number] * come, height: 6), row, radius: 3, fill: palette.textTertiary)
        }
    }

    private func ask(_ context: GraphicsContext) {
        circled(context)
        let window = faded(part(0.4, 0.52), context), rect = CGRect(x: 198, y: 20, width: 114, height: 110)
        box(rect, window, radius: 10, fill: palette.surfaceElevated, line: palette.accent)
        for (number, symbol) in ["lightbulb", "equal.square"].enumerated() {
            let tile = CGRect(x: rect.minX + 10 + CGFloat(number) * 49, y: rect.minY + 12, width: 45, height: 28)
            box(tile, window, radius: 6, fill: palette.accent.opacity(number == 0 && time > 0.62 ? 0.35 : 0.12))
            window.draw(Text(Image(systemName: symbol)).font(Letters.print.label(size: 13)).foregroundStyle(palette.accent), at: CGPoint(x: tile.midX, y: tile.midY))
        }
        // The answer comes line by line.
        for line in 0..<4 {
            let come = part(0.66 + Double(line) * 0.07, 0.74 + Double(line) * 0.07)
            box(CGRect(x: rect.minX + 10, y: rect.minY + 54 + CGFloat(line) * 13, width: (line == 3 ? 52 : 94) * come, height: 5), window, radius: 2.5, fill: palette.textTertiary)
        }
    }

    private func loop(_ context: GraphicsContext) {
        circled(context)
        let come = part(0.5, 0.75), card = faded(come, context)
        let rect = CGRect(x: 190 + 20 * come, y: 34, width: 100, height: 84)
        box(rect, card, radius: 10, fill: palette.surfaceElevated, line: palette.accent)
        text("v(s) = E[ G | s ]", at: CGPoint(x: rect.midX, y: rect.minY + 20), size: 10, palette.textPrimary, card, letters: .book)
        card.fill(Path(CGRect(x: rect.minX + 10, y: rect.midY - 6, width: rect.width - 20, height: 1)), with: .color(palette.border))
        handwriting("expected return", at: CGPoint(x: rect.minX + 10, y: rect.midY + 14), size: 12, part(0.75, 1) * 0.5, ink, card)
    }

    private func hands(_ context: GraphicsContext) {
        box(CGRect(x: 30, y: 10, width: 260, height: 130), context, fill: palette.surfaceElevated, line: palette.border)
        handwriting("the mean", at: CGPoint(x: 52, y: 40), size: 20, 1, ink, context)
        // It is held, it moves, and at its corner it grows.
        let held = part(0.12, 0.2), way = part(0.25, 0.55), size = 1 + 0.35 * part(0.68, 0.88)
        let corner = CGPoint(x: 52 + 64 * way, y: 62 + 14 * way), rect = CGRect(x: corner.x - 6, y: corner.y - 2, width: 112 * size, height: 32 * size)
        handwriting("V + α (G − V)", at: CGPoint(x: corner.x, y: corner.y + 14 * size), size: 18 * size, 1, ink, context)
        let on = faded(held, context)
        box(rect, on, radius: 3, line: palette.accent, width: 2)
        for place in [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)] {
            let dot = Path(ellipseIn: CGRect(x: place.x - 4, y: place.y - 4, width: 8, height: 8))
            on.fill(dot, with: .color(palette.surfaceElevated))
            on.stroke(dot, with: .color(palette.accent), lineWidth: 1.5)
        }
        let grows = part(0.58, 0.68), finger = CGPoint(x: rect.midX + (rect.maxX - rect.midX) * grows, y: rect.midY + (rect.maxY - rect.midY) * grows)
        faded(0.45 * part(0.02, 0.1) * (1 - part(0.9, 0.98)), context)
            .fill(Path(ellipseIn: CGRect(x: finger.x - 13, y: finger.y - 13, width: 26, height: 26)), with: .color(palette.accent))
    }

    private func beside(_ context: GraphicsContext) {
        box(CGRect(x: 10, y: 20, width: 130, height: 110), context, fill: palette.surfaceElevated, line: palette.border)
        words(CGRect(x: 24, y: 34, width: 102, height: 20), lines: 2, context)
        text("∇J = E[ G ∇log π ]", at: CGPoint(x: 75, y: 84), size: 11, palette.textPrimary, context, letters: .book)
        let open = part(0.05, 0.25), paper = faded(open, context)
        box(CGRect(x: 150, y: 8, width: 160, height: 134), paper, fill: palette.surfaceElevated, line: palette.accent)
        for (line, words) in ["∇J = ∇ ∫ p(τ) R dτ", "= ∫ p ∇log p  R dτ", "= E[ ∇log p  R ]"].enumerated() {
            let from = 0.25 + Double(line) * 0.24
            handwriting(words, at: CGPoint(x: 162, y: 36 + CGFloat(line) * 38), size: 15, part(from, from + 0.22) * 0.6, ink, paper)
        }
    }

    private func cover(_ context: GraphicsContext) {
        box(CGRect(x: 60, y: 10, width: 200, height: 130), context, fill: palette.surfaceElevated, line: palette.border)
        words(CGRect(x: 78, y: 28, width: 164, height: 20), lines: 2, context)
        text("V = V + α (G − V)", at: CGPoint(x: 160, y: 84), size: 17, palette.textPrimary, context, letters: .book)
        words(CGRect(x: 78, y: 118, width: 120, height: 6), lines: 1, context)
        let hidden = part(0.05, 0.2) * (1 - part(0.6, 0.75))
        let rect = CGRect(x: 78, y: 66, width: 164, height: 36), over = faded(hidden, context)
        box(rect, over, radius: 7, fill: Color(uiColor: PaperTint.yellowNote.color))
        text(L("Tap to check"), at: CGPoint(x: rect.midX, y: rect.midY), size: 13, Color(uiColor: PaperTint.yellowNote.color(of: PaperInk.word)), over)
        // The finger that taps it.
        let tap = part(0.45, 0.55) * (1 - part(0.62, 0.72))
        faded(tap * 0.5, context).fill(Path(ellipseIn: CGRect(x: rect.midX - 14, y: rect.midY - 14, width: 28, height: 28)), with: .color(palette.accent))
    }

    private func map(_ context: GraphicsContext) {
        let first = CGRect(x: 24, y: 40, width: 112, height: 72), second = CGRect(x: 196, y: 28, width: 100, height: 46)
        var rough = Path()
        rough.move(to: CGPoint(x: first.minX + 3, y: first.minY + 2))
        rough.addQuadCurve(to: CGPoint(x: first.maxX + 3, y: first.minY - 2), control: CGPoint(x: first.midX, y: first.minY - 6))
        rough.addQuadCurve(to: CGPoint(x: first.maxX - 2, y: first.maxY + 3), control: CGPoint(x: first.maxX - 3, y: first.midY))
        rough.addQuadCurve(to: CGPoint(x: first.minX - 2, y: first.maxY - 3), control: CGPoint(x: first.midX, y: first.maxY + 5))
        rough.addQuadCurve(to: CGPoint(x: first.minX + 5, y: first.minY - 3), control: CGPoint(x: first.minX + 3, y: first.midY))
        let clean = part(0.3, 0.38), before = faded(1 - clean, context), after = faded(clean, context)
        pen(rough, part(0, 0.28), before, ink)
        box(first, after, fill: palette.surfaceElevated, line: ink)
        box(CGRect(x: first.minX, y: first.minY, width: first.width, height: 24), after, fill: ink.opacity(0.18))
        handwriting("Actor", at: CGPoint(x: first.minX + 12, y: first.minY + 12), size: 14, part(0.38, 0.5) * 0.4, ink, context)
        handwriting("chooses actions", at: CGPoint(x: first.minX + 12, y: first.minY + 46), size: 13, part(0.5, 0.65) * 0.5, ink, context)
        var line = Path()
        line.move(to: CGPoint(x: first.maxX, y: first.midY))
        line.addCurve(to: CGPoint(x: second.minX, y: second.midY), control1: CGPoint(x: first.maxX + 30, y: first.midY), control2: CGPoint(x: second.minX - 30, y: second.midY))
        pen(line, part(0.68, 0.8), context, ink)
        let next = faded(part(0.8, 0.86), context), purple = FolderTint.purple.color(in: scheme)
        box(second, next, fill: palette.surfaceElevated, line: purple)
        handwriting("Critic", at: CGPoint(x: second.minX + 12, y: second.midY), size: 14, part(0.86, 1) * 0.4, purple, next)
    }

    private func pen(_ context: GraphicsContext) {
        box(CGRect(x: 10, y: 20, width: 145, height: 110), context, fill: palette.surfaceElevated, line: palette.border)
        box(CGRect(x: 165, y: 20, width: 145, height: 110), context, fill: palette.surfaceElevated, line: palette.border)
        let gone = faded(1 - part(0.42, 0.5), context)
        handwriting("not", at: CGPoint(x: 28, y: 76), size: 24, 1, ink, gone)
        handwriting("this", at: CGPoint(x: 84, y: 76), size: 24, 1, ink, context)
        var scribble = Path()
        scribble.move(to: CGPoint(x: 24, y: 90))
        for step in 1...9 { scribble.addLine(to: CGPoint(x: 24 + CGFloat(step) * 5.5, y: step.isMultiple(of: 2) ? 90 : 60)) }
        pen(scribble, part(0.1, 0.38), gone, ink)
        let middle = CGPoint(x: 237, y: 75), clean = part(0.86, 0.92)
        var rough = Path()
        rough.move(to: CGPoint(x: middle.x + 2, y: middle.y - 40))
        rough.addCurve(to: CGPoint(x: middle.x + 38, y: middle.y + 6), control1: CGPoint(x: middle.x + 28, y: middle.y - 40), control2: CGPoint(x: middle.x + 42, y: middle.y - 18))
        rough.addCurve(to: CGPoint(x: middle.x - 4, y: middle.y + 36), control1: CGPoint(x: middle.x + 34, y: middle.y + 28), control2: CGPoint(x: middle.x + 18, y: middle.y + 40))
        rough.addCurve(to: CGPoint(x: middle.x - 36, y: middle.y - 4), control1: CGPoint(x: middle.x - 26, y: middle.y + 34), control2: CGPoint(x: middle.x - 40, y: middle.y + 20))
        rough.addCurve(to: CGPoint(x: middle.x + 6, y: middle.y - 36), control1: CGPoint(x: middle.x - 34, y: middle.y - 30), control2: CGPoint(x: middle.x - 14, y: middle.y - 38))
        pen(rough, part(0.52, 0.78), faded(1 - clean, context), ink)
        pen(Path(ellipseIn: CGRect(x: middle.x - 37, y: middle.y - 37, width: 74, height: 74)), 1, faded(clean, context), ink)
    }

    private func type(_ context: GraphicsContext) {
        box(CGRect(x: 30, y: 20, width: 260, height: 110), context, fill: palette.surfaceElevated, line: palette.border)
        let change = part(0.55, 0.7), old = faded(1 - change, context), new = faded(change, context)
        handwriting("the mean is", at: CGPoint(x: 52, y: 56), size: 22, part(0, 0.2) * 0.8, ink, old)
        handwriting("V = V + (G − V) / n", at: CGPoint(x: 52, y: 96), size: 22, part(0.2, 0.5), ink, old)
        text("the mean is", at: CGPoint(x: 52, y: 56), size: 18, palette.textPrimary, new, anchor: .leading)
        text("V = V + (G − V) / n", at: CGPoint(x: 52, y: 96), size: 20, palette.textPrimary, new, letters: .book, anchor: .leading)
    }

    /// The slide turns when the video gets there, and the next part follows.
    private func watch(_ context: GraphicsContext) {
        let turn = part(0.4, 0.52), slide = CGRect(x: 24, y: 12, width: 168, height: 126)
        box(slide, context, fill: palette.surfaceElevated, line: palette.border)
        for page in 0..<2 {
            let on = faded(page == 0 ? 1 - turn : turn, context), color = (page == 0 ? FolderTint.blue : .green).color(in: scheme)
            box(CGRect(x: slide.minX + 14, y: slide.minY + 14, width: page == 0 ? 84 : 60, height: 9), on, radius: 4, fill: color)
            words(CGRect(x: slide.minX + 14, y: slide.minY + 38, width: 120, height: 60), lines: page == 0 ? 4 : 3, on)
        }
        let window = CGRect(x: 172, y: 40, width: 134, height: 94), screen = CGRect(x: window.minX, y: window.minY + 20, width: window.width, height: 74)
        box(window, context, radius: 10, fill: palette.surfaceElevated, line: palette.accent)
        let isSecond = time > 0.8
        text(isSecond ? L("Part 2") : L("Part 1"), at: CGPoint(x: window.minX + 10, y: window.minY + 10), size: 11, palette.textPrimary, context, anchor: .leading)
        text(isSecond ? L("2 of 2") : L("1 of 2"), at: CGPoint(x: window.maxX - 10, y: window.minY + 10), size: 10, palette.textSecondary, context, anchor: .trailing)
        box(screen, context, radius: 6, fill: palette.textPrimary.opacity(0.85))
        context.draw(Text(Image(systemName: "play.fill")).font(Letters.print.label(size: 20)).foregroundStyle(palette.surfaceElevated), at: CGPoint(x: screen.midX, y: screen.midY - 4))
        let bar = CGRect(x: screen.minX + 10, y: screen.maxY - 12, width: screen.width - 20, height: 4)
        box(bar, context, radius: 2, fill: palette.textTertiary)
        box(CGRect(x: bar.minX, y: bar.minY, width: max(bar.width * (isSecond ? part(0.8, 1) * 0.3 : part(0, 0.78)), 4), height: 4), context, radius: 2, fill: palette.accent)
    }

    private func times(_ context: GraphicsContext) {
        let steps = [L("10 min"), L("1 day"), L("3 days"), L("1 week")]
        var way = Path()
        way.move(to: CGPoint(x: 40, y: 75))
        way.addLine(to: CGPoint(x: 280, y: 75))
        context.stroke(way, with: .color(palette.border), lineWidth: 2)
        pen(way, part(0, 0.9), context, palette.accent, width: 3)
        for (number, step) in steps.enumerated() {
            let there = Double(number) / 3, come = part(there * 0.85, there * 0.85 + 0.12)
            let rect = CGRect(x: 10 + CGFloat(number) * 77, y: 58, width: 69, height: 34)
            box(rect, context, radius: 10, fill: palette.surfaceElevated, line: palette.border)
            let on = faded(come, context)
            box(rect, on, radius: 10, fill: palette.accentFill)
            text(step, at: CGPoint(x: rect.midX, y: rect.midY), size: 13, palette.textSecondary, faded(1 - come, context))
            text(step, at: CGPoint(x: rect.midX, y: rect.midY), size: 13, palette.onAccent, on)
        }
    }

    private func exam(_ context: GraphicsContext) {
        let middle = CGPoint(x: 80, y: 75), run = part(0, 0.9)
        let ring = Path { $0.addArc(center: middle, radius: 44, startAngle: .degrees(-90), endAngle: .degrees(270), clockwise: false) }
        context.stroke(ring, with: .color(palette.border), lineWidth: 8)
        pen(ring, 1 - run * 0.75, context, palette.accent, width: 8)
        let left = Int((90 - 68 * run).rounded())
        text("\(left):00", at: middle, size: 20, palette.textPrimary, context)
        text(L("\(Int((38 * run).rounded())) of 60"), at: CGPoint(x: 220, y: 62), size: 28, palette.textPrimary, context)
        let bar = CGRect(x: 160, y: 90, width: 120, height: 8)
        box(bar, context, radius: 4, fill: palette.border)
        box(CGRect(x: bar.minX, y: bar.minY, width: max(bar.width * 38 / 60 * run, 8), height: bar.height), context, radius: 4, fill: palette.positive)
    }

    private func search(_ context: GraphicsContext) {
        let field = CGRect(x: 40, y: 10, width: 240, height: 32), word = "variance"
        box(field, context, radius: 16, fill: palette.surfaceElevated, line: palette.border)
        context.stroke(Path(ellipseIn: CGRect(x: 54, y: 19, width: 11, height: 11)), with: .color(palette.textSecondary), lineWidth: 2)
        var stick = Path()
        stick.move(to: CGPoint(x: 64, y: 29))
        stick.addLine(to: CGPoint(x: 69, y: 34))
        context.stroke(stick, with: .color(palette.textSecondary), lineWidth: 2)
        let typed = String(word.prefix(Int((Double(word.count) * min(time / 0.4, 1)).rounded())))
        text(typed, at: CGPoint(x: 78, y: field.midY), size: 15, palette.textPrimary, context, anchor: .leading)
        let kinds: [(FolderTint, CGFloat)] = [(.blue, 150), (.green, 120), (.purple, 165)]
        for (row, kind) in kinds.enumerated() {
            let from = 0.45 + Double(row) * 0.15, come = part(from, from + 0.15), found = faded(come, context)
            let rect = CGRect(x: 40, y: 52 + CGFloat(row) * 32 + 8 * (1 - come), width: 240, height: 26)
            box(rect, found, fill: palette.surfaceElevated, line: palette.border)
            box(CGRect(x: rect.minX + 8, y: rect.minY + 6, width: 20, height: 14), found, radius: 3, fill: kind.0.color(in: scheme))
            box(CGRect(x: rect.minX + 38, y: rect.midY - 3, width: kind.1, height: 6), found, radius: 3, fill: palette.border)
        }
    }
}
