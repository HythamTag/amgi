//
//  EarlierAnswersPanel.swift
//  ReviewFeature
//

import AnkiKit
import PencilKit
import SwiftUI
import Theme
import UI
import UIKit

/// What was written on this card before, beside the card.
struct EarlierAnswersPanel: View {
    let card: CardID
    let book: AnswerBook
    let onClose: () -> Void

    @Environment(\.palette) private var palette
    @State private var answers: [EarlierAnswer] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("My Earlier Answers", bundle: .module).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
                Spacer()
                Button(L("Close"), systemImage: "xmark", action: onClose)
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("review.earlier.close")
            }
            .padding(.leading, AmgiSpacing.lg)
            .padding(.trailing, AmgiSpacing.xs)
            Divider()
            if answers.isEmpty {
                ContentUnavailableView(
                    L("No Earlier Answers"), systemImage: "pencil.and.scribble",
                    description: Text("What you write on this card is kept from now on.", bundle: .module)
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: AmgiSpacing.md) {
                        ForEach(answers) { answer in
                            EarlierAnswerRow(answer: answer)
                                .contextMenu {
                                    Button(L("Delete"), systemImage: "trash", role: .destructive) {
                                        book.remove(answer)
                                        answers.removeAll { $0.id == answer.id }
                                    }
                                }
                        }
                    }
                    .padding(AmgiSpacing.lg)
                }
            }
        }
        .background(palette.background)
        .task(id: card) { answers = book.answers(of: card) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review.earlier")
    }
}

private struct EarlierAnswerRow: View {
    let answer: EarlierAnswer

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme
    @State private var picture: UIImage?

    private var look: (title: String, color: Color) {
        switch answer.rating {
        case .again: (L("Again"), palette.danger)
        case .hard: (L("Hard"), palette.warning)
        case .good: (L("Good"), palette.positive)
        case .easy: (L("Easy"), palette.info)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            HStack {
                Text(answer.date, format: .dateTime.day().month(.wide).year())
                    .amgiFont(.captionBold)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Text(look.title).amgiFont(.captionBold).foregroundStyle(look.color)
            }
            if let picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: min(picture.size.width, 700), alignment: .leading)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AmgiSpacing.md)
        .background(palette.surface, in: .rect(cornerRadius: AmgiRadius.card))
        .task(id: colorScheme) { picture = answer.drawing()?.picture(in: colorScheme == .dark ? .dark : .light) }
    }
}

extension PKDrawing {
    /// Ink changes its colours on a dark page.
    @MainActor
    func picture(in style: UIUserInterfaceStyle) -> UIImage? {
        let area = bounds.insetBy(dx: -8, dy: -8)
        guard !strokes.isEmpty, area.width > 0, area.height > 0 else { return nil }
        var picture: UIImage?
        UITraitCollection(userInterfaceStyle: style).performAsCurrent {
            // Long answers would need too much memory at full size.
            picture = image(from: area, scale: min(2, 3000 / max(area.width, area.height)))
        }
        return picture
    }
}
