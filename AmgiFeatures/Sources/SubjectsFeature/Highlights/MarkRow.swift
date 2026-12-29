//
//  MarkRow.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme
import UI
import UIKit

/// One highlight, derivation or covered piece, with its picture.
struct MarkRow: View {
    let mark: Mark
    /// Made only when the row is on screen.
    let picture: () async -> UIImage?

    @Environment(\.palette) private var palette
    @State private var shown: UIImage?

    var body: some View {
        HStack(alignment: .top, spacing: AmgiSpacing.md) {
            Image(systemName: mark.kind.symbol)
                .foregroundStyle(mark.tint.map { Color(uiColor: $0.color) } ?? palette.accent)
                .frame(width: 24)
                .accessibilityLabel(mark.kind.title)
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                if !mark.title.isEmpty {
                    Text(verbatim: mark.title)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(4)
                }
                // Words are easier to read as words.
                if mark.kind != .highlight || mark.title.isEmpty {
                    Group {
                        if let shown {
                            Image(uiImage: shown).resizable().scaledToFit()
                        } else {
                            palette.surfaceElevated
                        }
                    }
                    .frame(maxWidth: 360, maxHeight: 84, alignment: .leading)
                    .clipShape(.rect(cornerRadius: AmgiRadius.small))
                    .accessibilityHidden(true)
                    .task(id: mark.id) { shown = await picture() }
                }
            }
            Spacer(minLength: AmgiSpacing.sm)
            Text("Page \(mark.pageName)", bundle: .module)
                .amgiFont(.caption, .monospacedDigits)
                .foregroundStyle(palette.textSecondary)
        }
        .padding(.vertical, AmgiSpacing.xs)
        .contentShape(.rect)
    }
}

/// Which kinds are shown. Only useful when there is more than one.
struct MarkFilter: View {
    let marks: [Mark]
    @Binding var kind: Mark.Kind?

    var body: some View {
        let kinds = Mark.Kind.allCases.filter { kind in marks.contains { $0.kind == kind } }
        if kinds.count > 1 {
            Picker(L("Show"), selection: $kind) {
                Text("All", bundle: .module).tag(Mark.Kind?.none)
                ForEach(kinds, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("marks.kind")
        }
    }
}

/// The highlights, derivations and covered pieces of an open document.
struct DocumentMarks: View {
    let model: DocumentModel
    let onOpen: (Mark) -> Void

    @State private var kind: Mark.Kind?

    var body: some View {
        let all = model.index.marks
        if all.isEmpty {
            ContentUnavailableView {
                Label(L("Nothing Marked Yet"), systemImage: "highlighter")
            } description: {
                Text(
                    model.canHighlight
                        ? L("Hold your finger on a word and drag, or draw a loop around a formula. Then choose a colour, write beside it or cover it.")
                        : L("Draw a loop around a formula. Then write beside it or cover it.")
                )
            }
        } else {
            List {
                MarkFilter(marks: all, kind: $kind)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                ForEach(all.filter { kind == nil || $0.kind == kind }) { mark in
                    HStack(spacing: 0) {
                        Button { onOpen(mark) } label: {
                            MarkRow(mark: mark) { [model] in await model.picture(page: mark.page, rect: mark.rect) }
                        }
                        .buttonStyle(.plain)
                        // A derivation has writing, so it is deleted where that
                        // can be seen.
                        if mark.kind != .derivation {
                            MoreMenu(for: mark.title.isEmpty ? mark.kind.title : mark.title) { removeButton(mark) }
                        }
                    }
                    .swipeActions(edge: .trailing) { if mark.kind != .derivation { removeButton(mark) } }
                }
                .groupedRows()
            }
            .groupedPage()
        }
    }

    private func removeButton(_ mark: Mark) -> some View {
        Button(mark.kind == .cover ? L("Uncover") : L("Remove"), systemImage: "minus.circle", role: .destructive) { remove(mark) }
    }

    private func remove(_ mark: Mark) {
        switch mark.kind {
        case .highlight: model.removeHighlight(mark.id)
        case .cover: model.index.covers.first { $0.id == mark.id }.map(model.delete)
        case .derivation: break
        }
    }
}
