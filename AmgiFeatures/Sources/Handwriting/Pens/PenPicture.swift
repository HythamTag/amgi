//
//  PenPicture.swift
//  Handwriting
//

import SwiftUI
import Theme

/// A pen that stands in the bar with its tip up.
struct PenPicture: View {
    static let size = CGSize(width: 30, height: 66)

    enum Look: Hashable {
        case pen(Pen.Kind)
        /// The one that asks for an answer.
        case answer
    }

    let look: Look
    var colour = Color.clear

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, _ in
            switch look {
            case .pen(.ball): ball(context)
            case .pen(.fine): fine(context)
            case .pen(.fountain): fountain(context)
            case .pen(.pencil): pencil(context)
            case .pen(.marker): marker(context)
            case .pen(.brush): brush(context)
            case .answer: answer(context)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityHidden(true)
    }

    // MARK: The kinds

    private func ball(_ context: GraphicsContext) {
        body(context, from: 33, band: 38)
        cone(context, top: 13, bottom: 33, narrow: 5.5, wide: 18)
        tip(context, points: [(12.2, 13), (14.4, 3.5), (15.6, 3.5), (17.8, 13)], with: .color(colour))
    }

    private func fine(_ context: GraphicsContext) {
        body(context, from: 31, band: 38)
        cone(context, top: 24, bottom: 31, narrow: 12, wide: 18)
        cone(context, top: 13, bottom: 24, narrow: 6, wide: 9)
        context.fill(Path(ellipseIn: CGRect(x: 14, y: 3, width: 2, height: 14)), with: .color(colour))
    }

    private func fountain(_ context: GraphicsContext) {
        body(context, from: 35, band: 39)
        cone(context, top: 31, bottom: 35, narrow: 14, wide: 18)
        var nib = Path()
        nib.move(to: CGPoint(x: 15, y: 3))
        nib.addQuadCurve(to: CGPoint(x: 22, y: 21), control: CGPoint(x: 18, y: 11))
        nib.addQuadCurve(to: CGPoint(x: 20, y: 31), control: CGPoint(x: 22.5, y: 27))
        nib.addLine(to: CGPoint(x: 10, y: 31))
        nib.addQuadCurve(to: CGPoint(x: 8, y: 21), control: CGPoint(x: 7.5, y: 27))
        nib.addQuadCurve(to: CGPoint(x: 15, y: 3), control: CGPoint(x: 12, y: 11))
        context.fill(nib, with: across([.metal, .light, .metalShade], from: 8, to: 22))
        var slit = Path()
        slit.move(to: CGPoint(x: 15, y: 5))
        slit.addLine(to: CGPoint(x: 15, y: 20))
        context.stroke(slit, with: .color(colour), lineWidth: 1.4)
        context.fill(Path(ellipseIn: CGRect(x: 13, y: 19, width: 4, height: 4)), with: .color(colour))
    }

    private func pencil(_ context: GraphicsContext) {
        let barrel = CGRect(x: 6, y: 26, width: 18, height: 40)
        context.fill(Path(barrel), with: .color(colour))
        // The light side and the dark side of its six edges.
        context.fill(Path(CGRect(x: 6, y: 26, width: 5, height: 40)), with: .color(PenLook.light.color(in: scheme).opacity(0.35)))
        context.fill(Path(CGRect(x: 19, y: 26, width: 5, height: 40)), with: .color(PenLook.metalShade.color(in: scheme).opacity(0.45)))
        var wood = Path()
        wood.move(to: CGPoint(x: 12.4, y: 11))
        wood.addLine(to: CGPoint(x: 17.6, y: 11))
        wood.addLine(to: CGPoint(x: 24, y: 28))
        wood.addQuadCurve(to: CGPoint(x: 18, y: 28), control: CGPoint(x: 21, y: 24.5))
        wood.addQuadCurve(to: CGPoint(x: 12, y: 28), control: CGPoint(x: 15, y: 24.5))
        wood.addQuadCurve(to: CGPoint(x: 6, y: 28), control: CGPoint(x: 9, y: 24.5))
        wood.closeSubpath()
        context.fill(wood, with: .color(PenLook.wood.color(in: scheme)))
        tip(context, points: [(12.4, 11), (14.6, 4), (15.4, 4), (17.6, 11)], with: .color(colour))
    }

    private func marker(_ context: GraphicsContext) {
        body(context, from: 31, band: 36, bandHeight: 6)
        cone(context, top: 15, bottom: 31, narrow: 10, wide: 18)
        tip(context, points: [(10, 16), (10, 9), (20, 4), (20, 16)], with: .color(colour))
    }

    private func brush(_ context: GraphicsContext) {
        body(context, from: 34, band: 39)
        cone(context, top: 23, bottom: 34, narrow: 11, wide: 18, looks: [.metal, .light, .metalShade])
        var hair = Path()
        hair.move(to: CGPoint(x: 15.5, y: 3))
        hair.addQuadCurve(to: CGPoint(x: 20.5, y: 23), control: CGPoint(x: 22, y: 14))
        hair.addLine(to: CGPoint(x: 9.5, y: 23))
        hair.addQuadCurve(to: CGPoint(x: 15.5, y: 3), control: CGPoint(x: 8, y: 13))
        context.fill(hair, with: .color(colour))
    }

    private func answer(_ context: GraphicsContext) {
        body(context, from: 27, band: nil)
        let shape = GraphicsContext.Shading.style(PenLook.answer)
        tip(context, points: [(9.5, 24), (13.8, 4), (16.2, 4), (20.5, 24)], with: shape)
        context.fill(Path(CGRect(x: 6, y: 26, width: 18, height: 2.5)), with: shape)
        context.draw(
            Text(verbatim: "AI").font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(PenLook.answer),
            at: CGPoint(x: 15, y: 37)
        )
    }

    // MARK: Parts

    private func body(_ context: GraphicsContext, from top: CGFloat, band: CGFloat?, bandHeight: CGFloat = 3.5) {
        let barrel = CGRect(x: 6, y: top, width: 18, height: Self.size.height - top)
        context.fill(Path(barrel), with: across([.middle, .light, .shade], from: 6, to: 24))
        for x in [6.25, 23.75] {
            var side = Path()
            side.move(to: CGPoint(x: x, y: top))
            side.addLine(to: CGPoint(x: x, y: Self.size.height))
            context.stroke(side, with: .color(PenLook.edge.color(in: scheme)), lineWidth: 0.5)
        }
        if let band { context.fill(Path(CGRect(x: 6, y: band, width: 18, height: bandHeight)), with: .color(colour)) }
    }

    private func cone(
        _ context: GraphicsContext, top: CGFloat, bottom: CGFloat, narrow: CGFloat, wide: CGFloat, looks: [PenLook] = [.middle, .light, .shade]
    ) {
        let middle = Self.size.width / 2
        var shape = Path()
        shape.move(to: CGPoint(x: middle - narrow / 2, y: top))
        shape.addLine(to: CGPoint(x: middle + narrow / 2, y: top))
        shape.addLine(to: CGPoint(x: middle + wide / 2, y: bottom))
        shape.addLine(to: CGPoint(x: middle - wide / 2, y: bottom))
        shape.closeSubpath()
        context.fill(shape, with: across(looks, from: middle - wide / 2, to: middle + wide / 2))
        context.stroke(shape, with: .color(PenLook.edge.color(in: scheme)), lineWidth: 0.5)
    }

    private func tip(_ context: GraphicsContext, points: [(x: CGFloat, y: CGFloat)], with shading: GraphicsContext.Shading) {
        var shape = Path()
        shape.addLines(points.map { CGPoint(x: $0.x, y: $0.y) })
        shape.closeSubpath()
        context.fill(shape, with: shading)
        // Rounds its corners.
        context.stroke(shape, with: shading, style: StrokeStyle(lineWidth: 1, lineJoin: .round))
    }

    private func across(_ looks: [PenLook], from left: CGFloat, to right: CGFloat) -> GraphicsContext.Shading {
        .linearGradient(
            Gradient(colors: looks.map { $0.color(in: scheme) }), startPoint: CGPoint(x: left, y: 0), endPoint: CGPoint(x: right, y: 0)
        )
    }
}
