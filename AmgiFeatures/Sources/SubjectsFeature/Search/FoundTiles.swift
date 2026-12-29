//
//  FoundTiles.swift
//  SubjectsFeature
//

import PencilKit
import SwiftUI
import Theme
import UI
import UIKit

/// The words that someone looked for are marked in it.
struct FoundWordsText: View {
    let text: String
    let query: SearchQuery

    @Environment(\.palette) private var palette

    var body: some View {
        var marked = AttributedString(), last = text.startIndex
        for range in query.ranges(in: text) where range.lowerBound >= last {
            marked += AttributedString(text[last..<range.lowerBound])
            var word = AttributedString(text[range])
            word.backgroundColor = palette.warning.opacity(0.35)
            marked += word
            last = range.upperBound
        }
        marked += AttributedString(text[last...])
        return Text(marked)
    }
}

struct FoundFileRow: View {
    let place: FoundPlace

    @Environment(\.palette) private var palette

    var body: some View {
        Image(systemName: place.file.symbol)
            .foregroundStyle(palette.accent)
            .frame(width: 28)
            .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
            Text(place.file.name)
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
            Text(place.subject.name)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .lineLimit(1)
    }
}

struct FoundSpokenRow: View {
    let place: FoundPlace
    let query: SearchQuery

    @Environment(\.palette) private var palette

    var body: some View {
        Image(systemName: "play.rectangle")
            .foregroundStyle(palette.accent)
            .frame(width: 28)
            .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
            FoundWordsText(text: place.words, query: query)
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            if case .moment(_, let time) = place.spot {
                Text(verbatim: "\(place.file.name), \(Duration.seconds(time).formatted(.time(pattern: time < 3600 ? .minuteSecond : .hourMinuteSecond)))")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

/// A small picture of the page.
struct FoundPageTile: View {
    let place: FoundPlace
    let writing: WritingFolder

    @State private var picture: UIImage?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            Color(uiColor: PaperTint.white.color)
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay {
                    if let picture { Image(uiImage: picture).resizable().scaledToFit() } else { ProgressView() }
                }
                .clipShape(.rect(cornerRadius: AmgiRadius.small))
                .accessibilityHidden(true)
            Text(place.file.name)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
            if let page = place.pageName {
                Text("Page \(page)", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(AmgiSpacing.sm)
        .background(palette.surface, in: .rect(cornerRadius: AmgiRadius.control))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .task(id: place.id) {
            guard let page = place.page else { return }
            let index = writing.loadIndex()
            picture = await FoundPictures.renderer.page(
                page, of: place.file.url, with: index, in: writing, ink: writing.ink(index.key(of: page)), pixels: 440
            )
        }
    }
}

/// Something of someone's own, as it looks on the paper.
struct FoundOwnTile: View {
    let place: FoundPlace
    let query: SearchQuery
    let writing: WritingFolder

    @State private var picture: UIImage?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            if let picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: picture.size.width / 2, maxHeight: 110, alignment: .leading)
                    .clipShape(.rect(cornerRadius: AmgiRadius.small))
                    .accessibilityLabel(place.words)
            } else {
                FoundWordsText(text: place.words, query: query)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(3)
            }
            Label {
                Text(origin).lineLimit(1)
            } icon: {
                Image(systemName: place.file.symbol)
            }
            .amgiFont(.caption)
            .foregroundStyle(palette.textSecondary)
        }
        .padding(AmgiSpacing.md)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .background(palette.surface, in: .rect(cornerRadius: AmgiRadius.control))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .task(id: place.id) { picture = await FoundPictures.own(place, in: writing) }
    }

    private var origin: String {
        guard !place.file.isBoard, !place.file.isMap, let page = place.pageName else { return place.file.name }
        if case .own(_, _, _, .some, _) = place.spot { return L("\(place.file.name), beside page \(page)") }
        return L("\(place.file.name), page \(page)")
    }
}

enum FoundPictures {
    static let renderer = PageRenderer()

    /// A piece of the paper around the words.
    static func own(_ place: FoundPlace, in folder: WritingFolder) async -> UIImage? {
        guard case .own(let page, let rect?, _, _, let key) = place.spot else { return nil }
        let around = rect.insetBy(dx: -14, dy: -10)
        if case .derivation(let id)? = key { return try? await DrawingThreads.run { ink(.derivation(id), around, in: folder) } }
        let index = folder.loadIndex()
        let size = CGSize(width: max(PaperLayout.pageWidth, around.maxX), height: max(around.maxY, 1))
        let side = index.side ?? SidePaper(), paper = CGRect(x: -side.left, y: 0, width: size.width + side.left + side.right, height: size.height)
        let area = around.intersection(paper)
        guard !area.isNull, area.width >= 1, area.height >= 1 else { return nil }
        let look = index.fullLook(of: page, size: size, document: place.file.url, folder: folder.url)
        return await renderer.image(of: look, region: area, pixels: min(area.width * 2, 1200), ink: folder.ink(key ?? index.key(of: page)))
    }

    /// The paper of a derivation is white.
    private static func ink(_ key: InkKey, _ area: CGRect, in folder: WritingFolder) -> UIImage? {
        guard let data = folder.ink(key), let drawing = try? PKDrawing(data: data), area.width >= 1, area.height >= 1 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: area.width * 2, height: area.height * 2)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            PaperTint.white.color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            drawing.picture(of: area, scale: 2).draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
