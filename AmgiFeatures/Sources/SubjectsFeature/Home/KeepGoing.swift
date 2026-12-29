//
//  KeepGoing.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import SwiftUI
import Theme
import UI
import UIKit

/// What was open last, with its real page. One tap goes on.
struct KeepGoing: View {
    let item: LastOpened
    let tint: FolderTint
    let isNew: Bool
    /// The page has room beside the words.
    let isWide: Bool
    let onOpen: () -> Void

    @State private var pages: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let shape = RoundedRectangle(cornerRadius: AmgiRadius.card, style: .continuous)

    var body: some View {
        Button(action: onOpen) {
            Group {
                if isWide, !typeSize.isAccessibilitySize {
                    HStack(alignment: .top, spacing: AmgiSpacing.xl) {
                        words
                        PagePaper(item: item, width: 420).padding(.trailing, AmgiSpacing.sm)
                    }
                    .padding(AmgiSpacing.xxl + AmgiSpacing.xs)
                    .frame(height: 300, alignment: .top)
                } else {
                    VStack(alignment: .leading, spacing: AmgiSpacing.xl) {
                        words
                        PagePaper(item: item, width: 280).frame(maxWidth: .infinity)
                    }
                    .padding([.horizontal, .top], AmgiSpacing.xl)
                    .frame(maxHeight: typeSize.isAccessibilitySize ? nil : 400, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { ground }
            .clipShape(Self.shape)
            .contentShape(Self.shape)
        }
        .buttonStyle(.pressScale)
        .amgiChromeShadow(Self.shape, radius: 18, y: 10, opacity: 0.16)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.continue")
        .task(id: item.id) { pages = await PageRenderer(isForTile: true).pageCount(of: item.file, in: item.folder) }
    }

    private var ground: some View {
        ZStack {
            tint.banner
            // Behind the words there are none.
            CoverArt(kind: .init(item.subject.name))
                .mask {
                    LinearGradient(
                        stops: [.init(color: .clear, location: 0.36), .init(color: .black, location: 0.62)], startPoint: .leading, endPoint: .trailing
                    )
                }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text(item.subject.name)
                .textCase(.uppercase)
                .amgiFont(.overline)
                .opacity(0.75)
                .lineLimit(1)
            Text(item.file.name)
                .amgiFont(.serifHero)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.leading)
            Text(place)
                .amgiFont(.body)
                .opacity(0.85)
            if let part {
                Capsule()
                    .fill(BookLook.print.opacity(0.25))
                    .frame(width: 250, height: 4)
                    .overlay(alignment: .leading) { Capsule().fill(BookLook.print).frame(width: max(4, 250 * part)) }
                    .padding(.top, AmgiSpacing.sm)
                    .accessibilityHidden(true)
            }
            Text(isNew ? L("Start") : L("Continue"))
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(tint.deep)
                .padding(.horizontal, AmgiSpacing.xl)
                .frame(minHeight: 46)
                .background(BookLook.print, in: .capsule)
                .fixedSize()
                .padding(.top, AmgiSpacing.md)
        }
        .foregroundStyle(BookLook.print)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// How far someone is, from 0 to 1.
    private var part: CGFloat? {
        guard let pages, pages > 1, !isNew else { return nil }
        return min(1, CGFloat(item.page + 1) / CGFloat(pages))
    }

    private var place: String {
        switch item.file.kind {
        case .board: L("Board")
        case .map: L("Map")
        case .pages, nil: pages.map { L("Page \(item.own ?? "\(min(item.page + 1, $0))") of \($0)") } ?? L("Page \(item.pageName)")
        }
    }
}

/// The page as a sheet on top of another one.
private struct PagePaper: View {
    let item: LastOpened
    let width: CGFloat

    private static let shape = RoundedRectangle(cornerRadius: AmgiSpacing.xs + AmgiSpacing.xxs, style: .continuous)

    var body: some View {
        FilePicture(file: item.file, folder: item.folder, page: item.page, written: item.written, pixels: width * 2.6, isWhole: true)
            .frame(width: width)
            .background(BookLook.print)
            .clipShape(Self.shape)
            .amgiChromeShadow(Self.shape, radius: 20, y: 12, opacity: 0.34)
            .background {
                Self.shape
                    .fill(BookLook.sheetBelow)
                    .rotationEffect(.degrees(4), anchor: .bottomLeading)
                    .offset(x: 10, y: 4)
            }
            .accessibilityHidden(true)
    }
}

/// The page of a file that was open last, with the writing on it.
struct FilePicture: View {
    let file: SubjectFile
    let folder: WritingFolder
    /// Counted from zero.
    let page: Int
    /// A new picture when something was written since.
    var written: Date?
    let pixels: CGFloat
    /// All of the page, as high as it is, instead of a part that fills a frame.
    var isWhole = false

    @Environment(\.palette) private var palette
    @State private var picture: UIImage?

    private struct Key: Equatable {
        let file: String
        let page: Int
        let written: Date?
    }

    var body: some View {
        Group {
            if let picture {
                Image(uiImage: picture).resizable().aspectRatio(contentMode: isWhole ? .fit : .fill)
            } else {
                Image(systemName: file.symbol)
                    .foregroundStyle(palette.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .aspectRatio(isWhole ? 4 / 3 : nil, contentMode: .fit)
            }
        }
        .accessibilityHidden(true)
        .task(id: Key(file: file.id, page: page, written: written)) {
            picture = await PageRenderer(isForTile: true).lastPage(of: file, in: folder, pixels: pixels)
        }
    }
}

/// A file that was open lately and is still there.
struct LastOpened: Identifiable {
    let subject: Subject
    let file: SubjectFile
    let folder: WritingFolder
    /// Counted from zero. Of a PDF always a printed one.
    let page: Int
    /// "3a" when someone was on an own page behind it.
    let own: String?
    let written: Date?

    var pageName: String { own ?? "\(page + 1)" }

    var id: String { subject.id + "/" + file.id }

    var detail: String {
        switch file.kind {
        case .board: L("\(subject.name), board")
        case .map: L("\(subject.name), map")
        case .pages, nil: L("\(subject.name), page \(pageName)")
        }
    }

    @MainActor
    init(_ file: SubjectFile, in subject: Subject, of files: SubjectFiles) {
        self.file = file
        self.subject = subject
        folder = files.writing(on: file, of: subject)
        let index = folder.loadIndex()
        page = index.slide(at: index.lastPage)
        own = index.lastPage == page ? nil : index.name(of: index.lastPage)
        written = folder.lastChange
    }

    /// A folder that was put away is over. Home doesn't ask to go on there.
    @MainActor
    static func load(from store: FolderStore) -> [LastOpened] {
        let folders = Dictionary(uniqueKeysWithValues: (store.active + [store.files.unsorted]).map { ($0.id, $0) })
        var contents: [Subject.ID: SubjectContents] = [:]
        return store.recent.entries.compactMap { entry in
            guard let subject = folders[entry.folder] else { return nil }
            let inside = contents[subject.id] ?? store.files.contents(of: subject)
            contents[subject.id] = inside
            guard let file = inside.all.first(where: { $0.id == entry.file }) else { return nil }
            return LastOpened(file, in: subject, of: store.files)
        }
    }

    /// Where to begin when nothing was open yet: the first lecture of the
    /// folder whose exam comes first.
    @MainActor
    static func first(in store: FolderStore, now: Date = .now) -> LastOpened? {
        let folders = store.active.sorted {
            HomeNumbers.order(store.settings(of: $0).examDate, before: store.settings(of: $1).examDate, now: now)
        }
        for subject in folders {
            let documents = store.files.contents(of: subject).documents
            let lecture = documents.first { $0.folder.localizedCaseInsensitiveContains("lecture") }
            if let file = lecture ?? documents.first { return LastOpened(file, in: subject, of: store.files) }
        }
        return nil
    }
}
