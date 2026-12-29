//
//  FileTile.swift
//  SubjectsFeature
//

import AppShared
import CoreGraphics
import SwiftUI
import Theme
import UI

/// The page of a file as a real sheet, as wide or as high as it is.
struct PaperPicture: View {
    let file: SubjectFile
    let folder: WritingFolder
    /// Counted from zero.
    let page: Int
    var written: Date?
    /// The most it can have.
    let height: CGFloat
    /// The height that a sheet of this form takes, if it may be `full` high.
    var full: CGFloat = 0
    var onHeight: (CGFloat) -> Void = { _ in }

    /// Width by height of the sheet. Zero until there is one.
    @State private var form: CGFloat = 0
    @State private var width: CGFloat = 0

    private static let shape = RoundedRectangle(cornerRadius: AmgiSpacing.xs, style: .continuous)

    var body: some View {
        FilePicture(file: file, folder: folder, page: page, written: written, pixels: 480, isWhole: true)
            .background(BookLook.print)
            .clipShape(Self.shape)
            .amgiChromeShadow(Self.shape, radius: 7, y: 4, opacity: 0.16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height > 0 ? $0.size.width / $0.size.height : 0 } action: { form = $0 }
            // They all stand on the same line, as on a shelf.
            .frame(maxWidth: .infinity, maxHeight: height, alignment: .bottomLeading)
            .frame(height: height, alignment: .bottomLeading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onChange(of: wanted) { _, new in if new > 0 { onHeight(new) } }
    }

    private var wanted: CGFloat { form > 0 && width > 0 ? min(full, (width / form).rounded(.up)) : 0 }
}

/// The tiles of one shelf. It is as high as its highest sheet: over slides,
/// which are flat, there is no gap.
struct TileShelf<Tile: View>: View {
    let files: [SubjectFile]
    /// Of a file, with the height for its picture and whom to tell the height
    /// that it needs.
    @ViewBuilder let tile: (SubjectFile, CGFloat, @escaping (CGFloat) -> Void) -> Tile

    @State private var heights: [SubjectFile.ID: CGFloat] = [:]

    private var height: CGFloat { files.compactMap { heights[$0.id] }.max() ?? TileSize.height }

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: TileSize.width), spacing: AmgiSpacing.xl, alignment: .top)],
            alignment: .leading, spacing: AmgiSpacing.xl
        ) {
            ForEach(files) { file in
                tile(file, height) { new in
                    // Not for a hair: the shelf would never stand still.
                    if (new - (heights[file.id] ?? 0)).magnitude > 1 { heights[file.id] = new }
                }
            }
        }
    }
}

enum TileSize {
    static let width: CGFloat = 172
    static let height: CGFloat = 138
}

/// A file on the shelf of its folder: a sheet, or a notebook. What else can
/// be done with it is behind the three dots, and behind a long press.
struct FileTile<Items: View>: View {
    let file: SubjectFile
    let folder: WritingFolder
    /// Where it was closed, counted from zero.
    let page: Int
    let detail: String?
    /// Of a notebook. All others show their page.
    let cover: FolderTint?
    let isRow: Bool
    var height = TileSize.height
    var onHeight: (CGFloat) -> Void = { _ in }
    /// Only for a lecture.
    var onStudy: (() -> Void)?
    let onOpen: () -> Void
    @ViewBuilder let items: Items

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onOpen) {
            if isRow {
                HStack(spacing: AmgiSpacing.md) {
                    picture(height: 48).frame(width: 64)
                    words
                    Spacer(minLength: 0)
                }
                .padding(.trailing, onStudy == nil ? 40 : 88)
                .frame(minHeight: 60)
                .contentShape(.rect)
            } else {
                VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                    picture(height: height)
                    words.padding(.trailing, AmgiSpacing.xxl)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
        }
        .buttonStyle(.pressScale)
        .accessibilityIdentifier("file.\(file.name)")
        .contextMenu { items }
        .overlay(alignment: isRow ? .trailing : .topTrailing) {
            if let onStudy { study(onStudy) }
        }
        .overlay(alignment: isRow ? .trailing : .topTrailing) {
            Menu { items } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(palette.textTertiary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                    .accessibilityLabel(L("More for “\(file.name)”"))
            }
            // Beside the first line of the name.
            .padding(.top, isRow ? 0 : height + AmgiSpacing.xxs)
            .offset(x: isRow ? 0 : AmgiSpacing.md)
            .accessibilityIdentifier("file.more.\(file.name)")
        }
    }

    /// In the corner of the page: the slides, videos, cards and tests of this
    /// lecture together.
    private func study(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .amgiFont(.captionBold)
                .foregroundStyle(palette.onAccent)
                .frame(width: 32, height: 32)
                .background(palette.accentFill, in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.pressScale)
        .hoverEffect(.highlight)
        .accessibilityLabel(L("Study “\(file.name)”"))
        .accessibilityIdentifier("file.study.\(file.name)")
        .padding(.top, isRow ? 0 : max(height - 48, 0))
        .padding(.trailing, isRow ? 44 : 4)
    }

    @ViewBuilder
    private func picture(height: CGFloat) -> some View {
        if let cover {
            NotebookCover(tint: cover)
                .frame(maxWidth: .infinity, maxHeight: height, alignment: .bottomLeading)
                .frame(height: height, alignment: .bottomLeading)
                .onAppear { if !isRow { onHeight(TileSize.height) } }
        } else {
            PaperPicture(
                file: file, folder: folder, page: page, written: folder.lastChange, height: height,
                full: TileSize.height, onHeight: isRow ? { _ in } : onHeight
            )
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
            Text(file.name)
                .amgiFont(isRow ? .body : .captionBold)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            if let detail {
                Text(detail)
                    .amgiFont(isRow ? .caption : .micro)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
        }
        .multilineTextAlignment(.leading)
    }
}

/// A few rows on one paper, for a page that is not a list.
struct RowGroup<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            if let title { ShelfTitle(title: title) }
            VStack(alignment: .leading, spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(.vertical, AmgiSpacing.xs)
                        if row.id != rows.last?.id { Divider() }
                    }
                }
            }
            .padding(.horizontal, AmgiSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
        }
        .frame(maxWidth: 720, alignment: .leading)
    }
}
