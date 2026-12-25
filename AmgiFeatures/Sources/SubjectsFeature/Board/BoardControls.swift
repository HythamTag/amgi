//
//  BoardControls.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// How large the board is on screen, and the way back when nothing is in
/// sight.
struct BoardZoomBar: View {
    let model: DocumentModel

    @Environment(\.palette) private var palette

    private var zoom: CGFloat { model.boardView.zoom }

    var body: some View {
        HStack(spacing: 0) {
            Button(L("Smaller"), systemImage: "minus") { model.zoomBoard?(.to(BoardView.step(from: zoom, larger: false))) }
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .disabled(zoom <= BoardView.smallest * 1.02)
            Menu {
                Button(L("Show Everything"), systemImage: "arrow.down.right.and.arrow.up.left") { model.zoomBoard?(.all) }
                    .disabled(model.contentRect == nil)
                    .accessibilityIdentifier("board.zoom.all")
                Button(L("Usual Size"), systemImage: "1.magnifyingglass") { model.zoomBoard?(.to(1)) }
            } label: {
                Text(verbatim: "\(Int((zoom * 100).rounded())) %")
                    .amgiFont(.body, .monospacedDigits)
                    .foregroundStyle(palette.textPrimary)
                    .frame(minWidth: 60, minHeight: 44)
            }
            .accessibilityLabel(L("Size: \(Int((zoom * 100).rounded())) percent"))
            .accessibilityIdentifier("board.zoom")
            Button(L("Larger"), systemImage: "plus") { model.zoomBoard?(.to(BoardView.step(from: zoom, larger: true))) }
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .disabled(zoom >= BoardView.largest / 1.02)
        }
        .amgiMaterial(.regular, in: .capsule)
        .padding(AmgiSpacing.md)
    }
}

/// Everything typed and every piece on a board, to go straight there.
struct BoardContents: View {
    let model: DocumentModel
    let onChoose: (PageItem) -> Void

    @Environment(\.palette) private var palette

    /// From left to right in rows, as someone would read it.
    private var items: [PageItem] {
        model.index.items.sorted {
            (($0.rect.minY / 300).rounded(), $0.rect.minX) < (($1.rect.minY / 300).rounded(), $1.rect.minX)
        }
    }

    var body: some View {
        if items.isEmpty {
            ContentUnavailableView {
                Label(L("Nothing to Go To Yet"), systemImage: "list.bullet.rectangle")
            } description: {
                Text("Text, notes, formulas and pictures of this board show up here.", bundle: .module)
            }
        } else {
            List {
                ForEach(items) { item in
                    Button { onChoose(item) } label: {
                        Label {
                            Text(item.spoken)
                                .amgiFont(.body)
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(2)
                        } icon: {
                            Image(systemName: item.symbol).foregroundStyle(palette.accent)
                        }
                    }
                }
                .groupedRows()
            }
            .groupedPage()
        }
    }
}

private extension PageItem {
    var symbol: String {
        switch content {
        case .text: "character.textbox"
        case .note: "note.text"
        case .formula: "function"
        case .picture: "photo"
        }
    }
}
