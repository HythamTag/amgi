//
//  PieceMenu.swift
//  SubjectsFeature
//

import SwiftUI
import Theme

/// What to do with the piece someone just looped. It opens at the loop.
struct PieceMenu: View {
    enum Choice: CaseIterable, Identifiable {
        case card, map, type, write, cover, copy, share

        var id: Self { self }

        var title: String {
            switch self {
            case .card: L("Make a Card")
            case .map: L("Put on a Map…")
            case .type: L("Turn Into Type")
            case .write: L("Write Beside It")
            case .cover: L("Cover for Testing")
            case .copy: L("Copy")
            case .share: L("Share…")
            }
        }

        var symbol: String {
            switch self {
            case .card: "rectangle.stack.badge.plus"
            case .map: NotebookKind.map.symbol
            case .type: "textformat"
            case .write: "square.and.pencil"
            case .cover: "eye.slash"
            case .copy: "doc.on.doc"
            case .share: "square.and.arrow.up"
            }
        }

        var identifier: String { "subjects.piece.\(self)" }
    }

    /// Beside something on a board is paper enough.
    var isOnBoard = false
    /// Only a document in a folder has maps beside it.
    var hasMaps = false
    /// Only my own handwriting can become type.
    var hasWriting = false
    let onChoose: (Choice) -> Void

    @Environment(\.palette) private var palette

    private var choices: [Choice] {
        Choice.allCases.filter { choice in
            switch choice {
            case .map: hasMaps
            case .type: hasWriting
            case .write: !isOnBoard
            default: true
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(choices) { choice in
                if choice == .copy { Divider() }
                Button { onChoose(choice) } label: {
                    HStack(spacing: AmgiSpacing.md) {
                        Text(choice.title)
                            .amgiFont(.body)
                            .foregroundStyle(palette.textPrimary)
                        Spacer(minLength: AmgiSpacing.xl)
                        Image(systemName: choice.symbol)
                            .foregroundStyle(palette.accent)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, AmgiSpacing.lg)
                    .frame(minHeight: 48)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(choice.identifier)
            }
        }
        .padding(.vertical, AmgiSpacing.sm)
        .frame(minWidth: 260)
        .fixedSize()
        .presentationCompactAdaptation(.popover)
    }
}
