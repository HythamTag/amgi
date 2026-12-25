//
//  SummarySheet.swift
//  SubjectsFeature
//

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
        side = UserDefaults.standard.string(forKey: CardMakerModel.kindKey).flatMap(CardMakerModel.AnswerKind.init)
            ?? (UIDevice.current.userInterfaceIdiom == .pad ? .written : .typed)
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
            Form {
                Section {
                    Group {
                        if let picture {
                            Image(uiImage: picture).resizable().scaledToFit().accessibilityLabel(L("The piece you looped"))
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 60, maxHeight: 180)
                }
                .groupedRows()
                Section {
                    Picker(L("Length"), selection: $model.kind) {
                        ForEach(SummaryModel.Kind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("summary.kind")
                    if model.side == .written {
                        PenTextField(pen: model.pen, tools: document.tools, height: model.kind == .line ? 130 : 260)
                    } else {
                        TextField(L("In your own words"), text: $model.text, axis: .vertical)
                            .lineLimit((model.kind == .line ? 1 : 3)...)
                            .accessibilityIdentifier("summary.text")
                    }
                    Button(model.side == .written ? L("Use the Keyboard") : L("Use the Pencil"), systemImage: model.side == .written ? "keyboard" : "pencil.tip") {
                        model.side = model.side == .written ? .typed : .written
                    }
                    .accessibilityIdentifier("summary.side")
                } footer: {
                    Text(model.kind.hint)
                }
                .groupedRows()
                Section {
                    Button(L("Make a Card"), systemImage: "rectangle.stack.badge.plus") { finish(.card) }
                        .accessibilityIdentifier("summary.card")
                    if document.maps != nil {
                        Button(L("Put on a Map…"), systemImage: NotebookKind.map.symbol) { finish(.map) }
                            .accessibilityIdentifier("summary.map")
                    }
                }
                .disabled(model.isEmpty)
                .groupedRows()
            }
            .groupedPage()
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
        // A stroke of the pen near the edge must not throw it away.
        .interactiveDismissDisabled(!model.isEmpty)
        .task { picture = await document.picture(page: model.piece.page, rect: model.piece.rect) }
    }

    private func finish(_ goal: Goal) {
        dismiss()
        onDone(goal)
    }
}
