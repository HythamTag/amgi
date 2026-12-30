//
//  WordMeaningView.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme

/// What someone knows about a word already: its box, and the way to it. It
/// opens at the word.
struct WordMeaningView: View {
    enum Choice {
        case slide(PageItem.Source)
        case map
        case study
    }

    let link: WordLink
    /// Of the map.
    let folder: URL
    /// Off where a round of cards can't start.
    let canStudy: Bool
    let onChoose: (Choice) -> Void

    @State private var cards: MapCards?
    @Environment(\.palette) private var palette
    @Environment(\.pageColour) private var pageColour

    private static let width: CGFloat = 300
    private static let most: CGFloat = 360

    private var drawing: MapBoxDrawing {
        var look = MapBoxLook(title: link.box.title, parts: link.box.parts, tint: link.tint)
        look.ink = MapInk(on: pageColour.tint)
        look.numbers = .init(cards: cards?.count ?? link.box.cards.count, known: cards?.known)
        return MapBoxDrawing(look, least: Self.width)
    }

    var body: some View {
        let drawing = drawing, height = drawing.size.size.height * Self.width / drawing.size.size.width
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            ScrollView {
                MapBoxPicture(id: link.id, drawing: drawing, folder: folder, width: Self.width)
                    .allowsHitTesting(false)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: Self.width, height: min(height, Self.most))
            .accessibilityIdentifier("word.meaning")
            if let slide = link.box.slide {
                row(L("Go There"), L("\(slide.name), page \(slide.pageName)"), "doc.text.magnifyingglass", .slide(slide))
                    .accessibilityIdentifier("word.slide")
            }
            row(L("On the Map"), link.map.name, NotebookKind.map.symbol, .map)
                .accessibilityIdentifier("word.map")
            if canStudy, let cards, cards.count > 0 {
                row(L("Study Its Cards"), cards.known?.label ?? "", "play", .study)
                    .accessibilityIdentifier("word.study")
            }
        }
        .padding(AmgiSpacing.md)
        .task {
            guard !link.box.cards.isEmpty else { return }
            cards = try? await MapNotes.read(link.box.cards).cards(link.box.cards)
        }
        .presentationCompactAdaptation(.popover)
    }

    private func row(_ title: String, _ more: String, _ symbol: String, _ choice: Choice) -> some View {
        Button { onChoose(choice) } label: {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: symbol)
                    .foregroundStyle(palette.accent)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                    if !more.isEmpty {
                        Text(more)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: Self.width, alignment: .leading)
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
