//
//  PieceMenu.swift
//  SubjectsFeature
//

import Handwriting
import SwiftUI
import Theme

/// What to do with a piece of a page that was chosen with the lasso, a finger
/// or a colour. It opens right there, with the order of `ChosenMenu`.
struct PieceMenu: View {
    enum Choice: Hashable, CaseIterable, Identifiable {
        case card, map, copy, cover
        /// Behind “More”.
        case ask, write, summary, copyWords, copyPicture, share

        static let first: [Choice] = [.card, .map, .copy, .cover]
        static let more: [Choice] = [.ask, .write, .summary, .copyWords, .copyPicture, .share]

        var id: Self { self }

        var title: String {
            switch self {
            case .card: L("New Card…")
            case .map: L("Put on a Map…")
            case .copy: L("Copy")
            case .cover: L("Cover")
            case .ask: L("Ask About It")
            case .write: L("Write Beside It")
            case .summary: L("My Summary…")
            case .copyWords: L("Copy the Words")
            case .copyPicture: L("Copy as a Picture")
            case .share: L("Share…")
            }
        }

        var symbol: String {
            switch self {
            case .card: "rectangle.stack.badge.plus"
            case .map: NotebookKind.map.symbol
            case .copy: "doc.on.doc"
            case .cover: "eye.slash"
            case .ask: "sparkles"
            case .write: "square.and.pencil"
            case .summary: "text.badge.checkmark"
            case .copyWords: "text.quote"
            case .copyPicture: "photo.on.rectangle"
            case .share: "square.and.arrow.up"
            }
        }

        var identifier: String { "subjects.piece.\(self)" }
    }

    /// Beside something on a board is paper enough.
    var isOnBoard = false
    /// Only a document in a folder has maps beside it.
    var hasMaps = false
    /// Words that someone selected are copied as words, everything else as a
    /// picture.
    var isWords = false
    /// Only printed words can be copied as words.
    var hasWords = false
    /// `nil` where nothing can have a colour. The colour it has now.
    var tint: HighlightTint??
    var onTint: (HighlightTint?) -> Void = { _ in }
    let onChoose: (Choice) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    private func isPossible(_ choice: Choice) -> Bool {
        switch choice {
        case .summary: hasWords
        case .copyWords: hasWords && !isWords
        case .copyPicture: isWords
        case .map: hasMaps
        case .write: !isOnBoard
        default: true
        }
    }

    var body: some View {
        let isNarrow = sizeClass == .compact
        let way = isNarrow ? AnyLayout(VStackLayout(spacing: AmgiSpacing.xs)) : AnyLayout(HStackLayout(spacing: 0))
        way {
            HStack(spacing: 0) {
                ForEach(Choice.first.filter(isPossible)) { choice in
                    Button { onChoose(choice) } label: { BarTile(title: choice.title, symbol: choice.symbol) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(choice.identifier)
                }
                if isNarrow { more }
            }
            if let tint { tints(tint) }
            if !isNarrow { more }
        }
        .padding(.horizontal, AmgiSpacing.sm)
        .padding(.vertical, AmgiSpacing.xs)
        .fixedSize()
        .presentationCompactAdaptation(.popover)
    }

    private var more: some View {
        Menu {
            ForEach(Choice.more.filter(isPossible)) { choice in
                Button(choice.title, systemImage: choice.symbol) { onChoose(choice) }
                    .accessibilityIdentifier(choice.identifier)
            }
        } label: {
            BarTile(title: L("More"), symbol: "ellipsis")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("subjects.piece.more")
    }

    /// One tap is enough to mark the words. The next one takes another colour,
    /// or none.
    private func tints(_ now: HighlightTint?) -> some View {
        HStack(spacing: 0) {
            ForEach(HighlightTint.allCases, id: \.self) { tint in
                Button { onTint(tint) } label: {
                    Circle()
                        .fill(Color(uiColor: tint.color))
                        .frame(width: 24, height: 24)
                        .padding(4)
                        .overlay { if tint == now { Circle().strokeBorder(palette.textPrimary, lineWidth: 2) } }
                        .frame(minWidth: 40, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Highlight: \(tint.name)"))
                .accessibilityAddTraits(tint == now ? .isSelected : [])
                .accessibilityIdentifier("subjects.tint.\(tint.rawValue)")
            }
            if now != nil {
                Button { onTint(nil) } label: {
                    Image(systemName: "eraser")
                        .amgiFont(.body)
                        .foregroundStyle(palette.accent)
                        .frame(minWidth: 40, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Remove Highlight"))
                .accessibilityIdentifier("subjects.tint.none")
            }
        }
        .padding(.horizontal, AmgiSpacing.xs)
    }
}

/// A picture over a word, as in the bar beside a chosen thing (`BesideBar`).
private struct BarTile: View {
    let title: String
    let symbol: String

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).amgiFont(.body).foregroundStyle(palette.accent).frame(height: 22).accessibilityHidden(true)
            Text(title).amgiFont(.caption).foregroundStyle(palette.textPrimary).lineLimit(1)
        }
        .padding(.horizontal, 9)
        .frame(minWidth: 56, minHeight: 58)
        .contentShape(.rect)
    }
}
