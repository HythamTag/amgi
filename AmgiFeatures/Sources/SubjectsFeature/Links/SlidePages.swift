//
//  SlidePages.swift
//  SubjectsFeature
//

import AppShared
import Handwriting
import SwiftUI
import Theme

/// The pages are made anew for another document, and after an older version
/// came back.
struct PagesID: Hashable {
    let model: ObjectIdentifier
    let round: Int
}

/// The pages of a document only to read, with everything written on them.
struct SlidePages: View {
    let model: DocumentModel

    @Environment(\.palette) private var palette

    var body: some View {
        if model.isLocked {
            PDFPasswordView(model: model)
        } else if model.pageCount == 0 {
            ContentUnavailableView(L("This PDF can't be opened"), systemImage: "doc.questionmark")
        } else {
            DocumentPages(model: model, content: DocumentPages.Content(model: model, accent: palette.accent)) { _, _ in }
                .id(PagesID(model: ObjectIdentifier(model), round: model.round))
                .slideColour(of: model)
        }
    }
}

extension DocumentPages.Content {
    @MainActor
    init(model: DocumentModel, accent: Color) {
        self.init(
            layout: model.layout, index: model.index, openDerivation: model.openDerivation?.id, isLooping: model.isLooping,
            mode: model.mode, liftedCovers: model.liftedCovers, chosenItem: model.chosenItem, picked: model.picked,
            hasLasso: model.mode == .write && model.tools.box.held == .lasso, typing: model.typing,
            target: model.target, framed: model.framed,
            preview: model.preview.shown.map { DocumentPages.PreviewLook(shown: $0, open: model.preview.open) }, selected: model.piece.flatMap { $0.lines.isEmpty ? nil : $0 }, map: model.map?.shown,
            words: model.mode == .test ? nil : model.words.round, paperIsOnTop: model.paperIsOnTop, allowsFinger: model.tools.allowsFinger,
            colour: model.colour, accent: accent
        )
    }
}

/// Finds the right page for a card: scroll to it, then link it.
struct SlideChooser: View {
    let question: String
    let model: DocumentModel
    /// The page, or `nil` for a card that belongs to no slide.
    let onChoose: (Int?) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            SlidePages(model: model)
                .background(palette.background)
                .safeAreaInset(edge: .top, spacing: 0) {
                    Text(question)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(AmgiSpacing.lg)
                        .background(palette.surface)
                }
                .navigationTitle(model.file.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Link to Page \(model.index.name(of: model.currentPage))")) { choose(model.currentPage) }
                            .accessibilityIdentifier("slide.choose")
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button(L("Belongs to No Slide")) { choose(nil) }
                    }
                }
        }
    }

    private func choose(_ page: Int?) {
        onChoose(page)
        dismiss()
    }
}
