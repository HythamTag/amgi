//
//  SummarySheet.swift
//  SubjectsFeature
//

import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI
import UIKit

/// A piece of a slide in my own words, shorter than the slide.
@Observable @MainActor
final class SummaryModel: Identifiable {
    enum Kind: String, CaseIterable, Identifiable {
        case line, points, steps

        var id: Self { self }

        var title: String {
            switch self {
            case .line: L("One Line")
            case .points: L("3 Points")
            case .steps: L("Steps")
            }
        }

        var hint: String {
            switch self {
            case .line: L("What is the one thing to remember?")
            case .points: L("Three short rows. Every row becomes a point.")
            case .steps: L("One row for each step. The numbers come by themselves.")
            }
        }

        var style: PenText.Style {
            switch self {
            case .line: .asWritten
            case .points: .points
            case .steps: .steps
            }
        }
    }

    let piece: Piece
    var kind = Kind.points
    var side: CardMakerModel.AnswerKind
    let pen = PenText()
    var text = ""

    init(piece: Piece) {
        self.piece = piece
        side = CardMakerModel.lastKind
    }

    var isEmpty: Bool { side == .written ? pen.isEmpty : text.allSatisfy(\.isWhitespace) }

    /// Typed rows, with a sign in front of each.
    private var typed: TypedText {
        let style: TypedText.LineStyle = switch kind {
        case .line: .text
        case .points: .bullet
        case .steps: .number
        }
        let rows = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return TypedText(lines: rows.map { TypedText.Line(style: style, parts: [.init(text: $0)]) })
    }

    /// For the answer of a card.
    func answer() async -> (text: String, picture: UIImage?) {
        guard side == .written else { return (typed.forCard, nil) }
        await pen.finish()
        return (pen.words(kind.style) ?? "", pen.picture)
    }

    /// For a box of a map.
    func parts(pictures: FormulaPage, folder: WritingFolder) async throws -> [MapPart] {
        guard side == .written else { return [MapPart(.words(typed))] }
        await pen.finish()
        return try await pen.parts(kind.style, pictures: pictures, folder: folder)
    }
}

struct SummarySheet: View {
    enum Goal { case card, map }

    @Bindable var model: SummaryModel
    let document: DocumentModel
    let onDone: (Goal) -> Void

    @State private var picture: UIImage?
    @State private var confirmsDiscard = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            page
                .background(palette.background)
                .penBar(document.tools, isShown: model.side == .written)
                .navigationTitle(L("My Summary"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("Cancel")) { if model.isEmpty { dismiss() } else { confirmsDiscard = true } }
                            .confirmationDialog(L("Discard this summary?"), isPresented: $confirmsDiscard, titleVisibility: .visible) {
                                Button(L("Discard"), role: .destructive) { dismiss() }
                                Button(L("Keep Editing"), role: .cancel) {}
                            }
                    }
                }
        }
        .presentationSizing(.page)
        // A stroke of the pen near the edge must not throw it away.
        .interactiveDismissDisabled(model.side == .written || !model.isEmpty)
        .task { picture = await document.picture(page: model.piece.page, rect: model.piece.rect) }
    }

    /// Paper stands still, and typed words are a page to scroll.
    @ViewBuilder
    private var page: some View {
        if model.side == .written {
            VStack(spacing: 0) {
                content
                goals
            }
            .frame(maxHeight: .infinity, alignment: .top)
        } else {
            // The keyboard must not cover what comes next.
            ScrollView { content }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom, spacing: 0) { goals.background(palette.background) }
        }
    }

    private var content: some View {
        VStack(spacing: AmgiSpacing.md) {
            Group {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFit().accessibilityLabel(L("The piece you looped"))
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 60, maxHeight: 180)
            HStack(spacing: AmgiSpacing.lg) {
                Picker(L("Length"), selection: $model.kind) {
                    ForEach(SummaryModel.Kind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("summary.kind")
                PenOrKeyboard(kind: $model.side)
                    .accessibilityIdentifier("summary.side")
            }
            if model.side == .written {
                PenPaper(title: L("In my own words"), hint: model.kind.hint, pen: model.pen, tools: document.tools, rows: model.kind == .line ? 1 : 3)
                    .frame(minHeight: 200, maxHeight: .infinity)
            } else {
                PaperBox(title: L("In my own words")) {
                    TextField(model.kind.hint, text: $model.text, axis: .vertical)
                        .lineLimit((model.kind == .line ? 1 : 3)...)
                        .padding(AmgiSpacing.md)
                        .accessibilityIdentifier("summary.text")
                } beside: {}
            }
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.md)
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity)
    }

    private var goals: some View {
        HStack(spacing: AmgiSpacing.md) {
            Button(L("Make a Card"), systemImage: "rectangle.stack.badge.plus") { finish(.card) }
                .accessibilityIdentifier("summary.card")
            if document.maps != nil {
                Button(L("Put on a Map…"), systemImage: NotebookKind.map.symbol) { finish(.map) }
                    .accessibilityIdentifier("summary.map")
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.bordered)
        .disabled(model.isEmpty)
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.sm)
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity)
    }

    private func finish(_ goal: Goal) {
        dismiss()
        onDone(goal)
    }
}
