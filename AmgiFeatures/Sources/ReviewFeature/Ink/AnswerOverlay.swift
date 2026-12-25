//
//  AnswerOverlay.swift
//  ReviewFeature
//

import AnkiKit
import PencilKit
import SwiftUI
import Theme
import UI
import UIKit

/// The own writing over the answer of the card. It can be moved and made
/// larger, until both formulas lie on each other.
struct AnswerOverlay: View {
    let html: String
    let css: String
    let ordinal: UInt32
    let drawing: PKDrawing
    /// Of the card, which can differ from the app.
    let style: UIUserInterfaceStyle

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var strength = 0.6
    @State private var place = CGSize(width: 24, height: 24)
    @State private var zoom = 1.0
    @GestureState private var drag = CGSize.zero
    @GestureState private var pinch = 1.0

    var body: some View {
        NavigationStack {
            ZStack(alignment: .topLeading) {
                ReviewCardPreview()
                    .card(html: html, css: css, isAnswerSide: true, ordinal: ordinal)
                    .opacity(1 - max(0, strength - 0.6) * 1.5)
                writing
            }
            .clipped()
            .safeAreaInset(edge: .bottom, spacing: 0) { slider }
            .background(palette.background)
            .navigationTitle(L("Over the Answer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
        }
        .presentationSizing(.page)
        .accessibilityIdentifier("review.overlay")
    }

    @ViewBuilder
    private var writing: some View {
        if let picture = drawing.picture(in: style) {
            Image(uiImage: picture)
                .scaleEffect(zoom * pinch, anchor: .topLeading)
                .opacity(min(1, strength / 0.6))
                .contentShape(.rect)
                .offset(x: place.width + drag.width, y: place.height + drag.height)
                .gesture(
                    DragGesture()
                        .updating($drag) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            place.width += value.translation.width
                            place.height += value.translation.height
                        }
                        .simultaneously(
                            with: MagnifyGesture()
                                .updating($pinch) { value, state, _ in state = value.magnification }
                                .onEnded { zoom = min(max(zoom * $0.magnification, 0.3), 3) }
                        )
                )
                .accessibilityLabel(L("My writing"))
        }
    }

    private var slider: some View {
        VStack(spacing: AmgiSpacing.xs) {
            HStack(spacing: AmgiSpacing.md) {
                Text("Answer", bundle: .module)
                Slider(value: $strength, in: 0...1) { Text("My writing", bundle: .module) }
                    .frame(maxWidth: 320)
                    .accessibilityIdentifier("review.overlay.strength")
                Text("Mine", bundle: .module)
            }
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(palette.textPrimary)
            Text("Drag your writing over the answer. Pinch it to change its size.", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .padding(AmgiSpacing.lg)
        .frame(maxWidth: .infinity)
        .background(palette.surface)
    }
}
