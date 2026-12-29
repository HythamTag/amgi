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
        VStack(spacing: AmgiSpacing.sm) {
            HStack(spacing: AmgiSpacing.sm) {
                ForEach(Choice.first.filter(isPossible)) { choice in
                    ActionTile(choice.title, choice.symbol) { onChoose(choice) }.accessibilityIdentifier(choice.identifier)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, AmgiSpacing.sm)
            if let tint { tints(tint) }
            Divider()
            Menu {
                ForEach(Choice.more.filter(isPossible)) { choice in
                    Button(choice.title, systemImage: choice.symbol) { onChoose(choice) }
                        .accessibilityIdentifier(choice.identifier)
                }
            } label: {
                HStack(spacing: AmgiSpacing.md) {
                    Text("More", bundle: .module).foregroundStyle(palette.textPrimary)
                    Spacer(minLength: AmgiSpacing.xl)
                    Image(systemName: "ellipsis").foregroundStyle(palette.accent).accessibilityHidden(true)
                }
                .amgiFont(.body)
                .padding(.horizontal, AmgiSpacing.lg)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("subjects.piece.more")
        }
        .padding(.top, AmgiSpacing.md)
        .padding(.bottom, AmgiSpacing.xs)
        // Every name in one line, and on an iPhone as wide as there is room.
        .frame(minWidth: sizeClass == .compact ? 340 : 440)
        .fixedSize()
        .presentationCompactAdaptation(.popover)
    }

    private func tints(_ now: HighlightTint?) -> some View {
        VStack(spacing: AmgiSpacing.sm) {
            HStack(spacing: AmgiSpacing.xs) {
                Text("Highlight", bundle: .module)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                Spacer(minLength: AmgiSpacing.lg)
                ForEach(HighlightTint.allCases, id: \.self) { tint in
                    Button { onTint(tint) } label: {
                        Circle()
                            .fill(Color(uiColor: tint.color))
                            .frame(width: 26, height: 26)
                            .padding(5)
                            .overlay { if tint == now { Circle().strokeBorder(palette.textPrimary, lineWidth: 2) } }
                            .frame(minWidth: 40, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tint.name)
                    .accessibilityAddTraits(tint == now ? .isSelected : [])
                    .accessibilityIdentifier("subjects.tint.\(tint.rawValue)")
                }
            }
            .padding(.leading, AmgiSpacing.lg)
            .padding(.trailing, AmgiSpacing.sm)
            if now != nil {
                Button { onTint(nil) } label: {
                    HStack {
                        Text("Remove Highlight", bundle: .module).foregroundStyle(palette.textPrimary)
                        Spacer(minLength: AmgiSpacing.xl)
                        Image(systemName: "eraser").foregroundStyle(palette.accent).accessibilityHidden(true)
                    }
                    .amgiFont(.body)
                    .padding(.horizontal, AmgiSpacing.lg)
                    .frame(minHeight: 48)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("subjects.tint.none")
            }
        }
    }
}
