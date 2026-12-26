//
//  NewThings.swift
//  SubjectsFeature
//

import CoreGraphics
import SwiftUI
import Theme
import UI

/// Small drawings of what someone can begin. They look like the things on a
/// desk, so nobody has to read first.
struct NewThing: View {
    enum Kind { case note, lecture, notebook, map, board }

    static let width: CGFloat = 64
    static let height: CGFloat = 56

    let kind: Kind

    @Environment(\.colorScheme) private var scheme

    private var paper: Color { BookLook.paper(in: scheme) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch kind {
            case .note: note
            case .lecture: lecture
            case .notebook: notebook
            case .map: map
            case .board: board
            }
        }
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    // MARK: Pictures

    @ViewBuilder
    private var note: some View {
        sheet(CGRect(x: 13, y: 5, width: 36, height: 46), paper)
        lines(FolderTint.blue.color(in: .light), 1.8) { path in
            path.move(to: CGPoint(x: 19, y: 17))
            path.addCurve(to: CGPoint(x: 31, y: 17), control1: CGPoint(x: 24, y: 11), control2: CGPoint(x: 27, y: 23))
            path.addCurve(to: CGPoint(x: 42, y: 16), control1: CGPoint(x: 35, y: 12), control2: CGPoint(x: 38, y: 20))
            path.move(to: CGPoint(x: 19, y: 26))
            path.addLine(to: CGPoint(x: 41, y: 26))
            path.move(to: CGPoint(x: 19, y: 34))
            path.addLine(to: CGPoint(x: 32, y: 34))
        }
        // A pencil, its point on the paper.
        shape(FolderTint.orange.color(in: .dark)) { path in
            path.addLines([CGPoint(x: 53, y: 11), CGPoint(x: 58, y: 14), CGPoint(x: 45, y: 38), CGPoint(x: 40, y: 35)])
            path.closeSubpath()
        }
        shape(FolderTint.orange.deep) { path in
            path.addLines([CGPoint(x: 40, y: 35), CGPoint(x: 45, y: 38), CGPoint(x: 38.5, y: 43)])
            path.closeSubpath()
        }
    }

    @ViewBuilder
    private var lecture: some View {
        sheet(CGRect(x: 6, y: 10, width: 48, height: 35), paper)
        lines(FolderTint.red.color(in: .light), 3) { path in
            path.move(to: CGPoint(x: 13, y: 18))
            path.addLine(to: CGPoint(x: 31, y: 18))
        }
        lines(FolderTint.gray.color(in: .dark).opacity(0.6), 2) { path in
            for (y, end) in [(26.0, 45.0), (32, 41), (38, 32)] {
                path.move(to: CGPoint(x: 12, y: y))
                path.addLine(to: CGPoint(x: end, y: y))
            }
        }
        Circle()
            .fill(FolderTint.red.color(in: .light))
            .frame(width: 20, height: 20)
            .offset(x: 42, y: 33)
        lines(BookLook.print, 2) { path in
            path.move(to: CGPoint(x: 52, y: 38.5))
            path.addLine(to: CGPoint(x: 52, y: 47.5))
            path.move(to: CGPoint(x: 47.5, y: 43))
            path.addLine(to: CGPoint(x: 56.5, y: 43))
        }
    }

    @ViewBuilder
    private var notebook: some View {
        sheet(CGRect(x: 13, y: 4, width: 38, height: 48), FolderTint.blue.cover)
        BookLook.spine.frame(width: 6, height: 48).offset(x: 13, y: 4)
        Rectangle()
            .fill(BookLook.print.opacity(0.92))
            .frame(width: 18, height: 9)
            .offset(x: 26, y: 13)
    }

    @ViewBuilder
    private var map: some View {
        lines(FolderTint.green.color(in: .light), 2) { path in
            for y in [12.0, 28, 44] {
                path.move(to: CGPoint(x: 24, y: 28))
                path.addCurve(to: CGPoint(x: 42, y: y), control1: CGPoint(x: 34, y: 28), control2: CGPoint(x: 32, y: y))
            }
        }
        sheet(CGRect(x: 4, y: 19, width: 22, height: 18), FolderTint.green.cover)
        ForEach([CGFloat(5), 21.5, 38], id: \.self) { top in sheet(CGRect(x: 41, y: top, width: 20, height: 13), paper) }
    }

    @ViewBuilder
    private var board: some View {
        sheet(CGRect(x: 4, y: 7, width: 56, height: 42), paper)
        Rectangle()
            .fill(Color(uiColor: PaperTint.yellowNote.color))
            .frame(width: 16, height: 16)
            .rotationEffect(.degrees(-5))
            .offset(x: 12, y: 14)
        Rectangle()
            .fill(Color(uiColor: PaperTint.pinkNote.color))
            .frame(width: 16, height: 16)
            .rotationEffect(.degrees(5))
            .offset(x: 35, y: 24)
        lines(FolderTint.purple.color(in: .light), 1.6) { path in
            path.move(to: CGPoint(x: 30, y: 20))
            path.addQuadCurve(to: CGPoint(x: 41, y: 22), control: CGPoint(x: 37, y: 17))
        }
    }

    // MARK: Parts

    private func sheet(_ frame: CGRect, _ fill: some ShapeStyle) -> some View {
        let shape = RoundedRectangle(cornerRadius: AmgiSpacing.xs, style: .continuous)
        return shape
            .fill(fill)
            .frame(width: frame.width, height: frame.height)
            .amgiChromeShadow(shape, radius: 3, y: 2, opacity: 0.24)
            .offset(x: frame.minX, y: frame.minY)
    }

    private func lines(_ colour: Color, _ width: CGFloat, _ draw: @escaping (inout Path) -> Void) -> some View {
        Path(draw).stroke(colour, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func shape(_ colour: Color, _ draw: @escaping (inout Path) -> Void) -> some View { Path(draw).fill(colour) }
}
