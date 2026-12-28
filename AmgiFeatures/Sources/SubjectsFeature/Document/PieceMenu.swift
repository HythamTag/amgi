//
//  PieceMenu.swift
//  SubjectsFeature
//

import Handwriting
import SwiftUI
import Theme

/// What to do with the piece someone just looped. It opens at the loop.
struct PieceMenu: View {
    enum Choice: Hashable, CaseIterable, Identifiable {
        /// Somebody else answers them. They stand in a row on top.
        case explain, solve, ask
        /// What the piece becomes. The row below.
        case card, map, type
        case write, cover
        /// Behind “More”.
        case summary, copyWords, copy, share

        static let questions: [Choice] = [.explain, .solve, .ask]
        static let results: [Choice] = [.card, .map, .type]
        static let more: [Choice] = [.summary, .copyWords, .copy, .share]

        var id: Self { self }

        var title: String {
            switch self {
            case .explain: L("Explain")
            case .solve: L("Solve")
            case .ask: L("Ask…")
            case .card: L("New Card")
            case .summary: L("My Summary…")
            case .map: L("Put on a Map")
            case .type: L("Turn Into Type")
            case .write: L("Write Beside It")
            case .cover: L("Cover for Testing")
            case .copyWords: L("Copy the Words")
            case .copy: L("Copy as a Picture")
            case .share: L("Share…")
            }
        }

        var symbol: String {
            switch self {
            case .explain: "lightbulb"
            case .solve: "equal.square"
            case .ask: "questionmark.bubble"
            case .card: "rectangle.stack.badge.plus"
            case .summary: "text.badge.checkmark"
            case .map: NotebookKind.map.symbol
            case .type: "textformat"
            case .write: "square.and.pencil"
            case .cover: "eye.slash"
            case .copyWords: "doc.on.doc"
            case .copy: "photo.on.rectangle"
            case .share: "square.and.arrow.up"
            }
        }

        var identifier: String { "subjects.piece.\(self)" }

        /// What an assistant is asked. `nil` for everything that needs none.
        var question: AssistantQuestion.Kind? {
            switch self {
            case .explain: .explain
            case .solve: .solve
            case .ask: .own
            default: nil
            }
        }
    }

    /// Beside something on a board is paper enough.
    var isOnBoard = false
    /// Only a document in a folder has maps beside it.
    var hasMaps = false
    /// Only my own handwriting can become type.
    var hasWriting = false
    /// Only printed words can be copied as words.
    var hasWords = false
    /// `nil` where nothing can have a colour. The colour it has now.
    var tint: HighlightTint??
    var onTint: (HighlightTint?) -> Void = { _ in }
    let onChoose: (Choice) -> Void

    @Environment(\.palette) private var palette

    private func isPossible(_ choice: Choice) -> Bool {
        switch choice {
        case .summary, .copyWords: hasWords
        case .map: hasMaps
        case .type: hasWriting
        case .write: !isOnBoard
        default: true
        }
    }

    var body: some View {
        VStack(spacing: AmgiSpacing.sm) {
            tiles(Choice.questions)
            tiles(Choice.results.filter(isPossible))
            Divider()
            if let tint { tints(tint) }
            VStack(spacing: 0) {
                ForEach([Choice.write, .cover].filter(isPossible)) { choice in
                    Button { onChoose(choice) } label: { row(choice.title, choice.symbol) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(choice.identifier)
                }
                Menu {
                    ForEach(Choice.more.filter(isPossible)) { choice in
                        Button(choice.title, systemImage: choice.symbol) { onChoose(choice) }
                            .accessibilityIdentifier(choice.identifier)
                    }
                } label: {
                    row(L("More"), "ellipsis")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("subjects.piece.more")
            }
        }
        .padding(.vertical, AmgiSpacing.sm)
        .frame(minWidth: 320)
        .fixedSize()
        .presentationCompactAdaptation(.popover)
    }

    private func row(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            Text(title)
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
            Spacer(minLength: AmgiSpacing.xl)
            Image(systemName: symbol)
                .foregroundStyle(palette.accent)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .frame(minHeight: 48)
        .contentShape(.rect)
    }

    /// What people want most, large enough to hit without looking for it.
    private func tiles(_ choices: [Choice]) -> some View {
        HStack(spacing: AmgiSpacing.sm) {
            ForEach(choices) { choice in
                Button { onChoose(choice) } label: {
                    VStack(spacing: AmgiSpacing.xs) {
                        Image(systemName: choice.symbol).foregroundStyle(palette.accent).accessibilityHidden(true)
                        Text(choice.title).amgiFont(.caption).foregroundStyle(palette.textPrimary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(palette.accent.opacity(0.1), in: .rect(cornerRadius: AmgiRadius.small))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(choice.identifier)
            }
        }
        .padding(.horizontal, AmgiSpacing.sm)
    }

    /// The colours come before the rest: that is what most people want with
    /// words.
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
            Divider()
        }
    }
}
