//
//  DraftPanel.swift
//  SubjectsFeature
//

import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI

/// The draft paper: a small sheet in front of the pages. It can be moved out
/// of the way.
struct DraftPanel: View {
    let model: DocumentModel
    let draft: DraftPaper
    /// Room on the screen, so that the panel can't leave it.
    let screen: CGSize
    let onKeep: () -> Void

    @State private var place = CGSize.zero
    @GestureState private var drag = CGSize.zero
    @Environment(\.palette) private var palette

    private var size: CGSize {
        CGSize(width: min(DraftPaper.paperWidth + 60, screen.width - 2 * AmgiSpacing.lg), height: min(440, screen.height * 0.55))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            DraftSheet(model: model, draft: draft)
        }
        .frame(width: size.width, height: size.height)
        .background(palette.surface, in: .rect(cornerRadius: AmgiRadius.card))
        .clipShape(.rect(cornerRadius: AmgiRadius.card))
        .overlay { RoundedRectangle(cornerRadius: AmgiRadius.card).strokeBorder(palette.border, lineWidth: 1) }
        .offset(allowed(place.moved(drag)))
        .padding(AmgiSpacing.lg)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Draft Paper"))
    }

    private var header: some View {
        DraftHeader(model: model, draft: draft, onKeep: onKeep)
            .background {
                // A place to hold the paper, between the buttons.
                palette.surface.contentShape(.rect).gesture(
                    DragGesture(coordinateSpace: .global)
                        .updating($drag) { value, state, _ in state = value.translation }
                        .onEnded { place = allowed(place.moved($0.translation)) }
                )
            }
    }

    /// It starts in the lower right corner.
    private func allowed(_ move: CGSize) -> CGSize {
        let room = CGSize(width: screen.width - size.width - 2 * AmgiSpacing.lg, height: screen.height - size.height - 2 * AmgiSpacing.lg)
        return CGSize(width: min(max(move.width, -max(room.width, 0)), 0), height: min(max(move.height, -max(room.height, 0)), 0))
    }
}

/// On an iPhone it comes from below.
struct DraftCover: View {
    let model: DocumentModel
    let draft: DraftPaper
    let onKeep: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            DraftHeader(model: model, draft: draft, onKeep: onKeep)
            Divider()
            DraftSheet(model: model, draft: draft)
        }
        .penBar(model.tools)
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
}

private struct DraftHeader: View {
    let model: DocumentModel
    let draft: DraftPaper
    let onKeep: () -> Void

    @State private var old: PKDrawing?
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.sm) {
            Button(L("Close Draft Paper"), systemImage: "xmark") { model.toggleDraft() }
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                .accessibilityIdentifier("draft.close")
            Text("Draft Paper", bundle: .module)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
            Spacer(minLength: 0)
            if draft.isEmpty, let old {
                Button(L("Undo")) {
                    draft.replace(with: old)
                    self.old = nil
                }
                .accessibilityIdentifier("draft.undo")
            } else {
                Button(L("New Sheet")) {
                    old = draft.ink
                    draft.replace(with: PKDrawing())
                }
                .disabled(draft.isEmpty)
                .accessibilityIdentifier("draft.new")
            }
            if model.canKeepDraft {
                Button(L("Keep It"), action: onKeep)
                    .fontWeight(.semibold)
                    .disabled(draft.isEmpty)
                    .accessibilityIdentifier("draft.keep")
                    .padding(.horizontal, AmgiSpacing.sm)
            }
        }
        .frame(minHeight: 52)
        .padding(.horizontal, AmgiSpacing.xs)
    }
}

private struct DraftSheet: View {
    let model: DocumentModel
    let draft: DraftPaper

    var body: some View {
        PaperCanvas(drawing: draft.ink, tools: model.tools, width: DraftPaper.paperWidth) { [draft] in draft.write($0) }
            .id(draft.sheet)
    }
}

private extension CGSize {
    func moved(_ by: CGSize) -> CGSize { CGSize(width: width + by.width, height: height + by.height) }
}
