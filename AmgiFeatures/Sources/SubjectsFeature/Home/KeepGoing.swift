//
//  KeepGoing.swift
//  SubjectsFeature
//

import Foundation
import SwiftUI
import Theme
import UIKit

/// What was open last, large enough to know it again. One tap goes on.
struct KeepGoing: View {
    let item: LastOpened
    let isNew: Bool
    let onOpen: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                // The picture takes the height that a long list beside it needs.
                Rectangle()
                    .fill(palette.surface)
                    .frame(minHeight: 250, idealHeight: 250, maxHeight: .infinity)
                    .overlay(alignment: .top) {
                        FilePicture(file: item.file, folder: item.folder, page: item.page, written: item.written, pixels: 1100)
                    }
                    .clipped()
                HStack(spacing: AmgiSpacing.md) {
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text(item.file.name)
                            .amgiFont(.cardTitle)
                            .foregroundStyle(palette.textPrimary)
                        Text(item.detail)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(isNew ? L("Start") : L("Continue"))
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, AmgiSpacing.lg)
                        .frame(minHeight: 44)
                        .background(palette.accentFill, in: .capsule)
                        .fixedSize()
                }
                .padding(AmgiSpacing.lg)
            }
            .background(palette.surfaceElevated)
            .clipShape(.rect(cornerRadius: AmgiRadius.hero))
            .contentShape(.rect(cornerRadius: AmgiRadius.hero))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.continue")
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
                Image(uiImage: picture).resizable().scaledToFill()
            } else {
                Image(systemName: file.symbol)
                    .foregroundStyle(palette.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityHidden(true)
        .task(id: Key(file: file.id, page: page, written: written)) {
            picture = await PageRenderer().lastPage(of: file, in: folder, pixels: pixels)
        }
    }
}

/// A file that was open lately and is still there.
struct LastOpened: Identifiable {
    let subject: Subject
    let file: SubjectFile
    let folder: WritingFolder
    /// Counted from zero.
    let page: Int
    let written: Date?

    var id: String { subject.id + "/" + file.id }

    var detail: String {
        switch file.kind {
        case .board: L("\(subject.name), board")
        case .map: L("\(subject.name), map")
        case .pages, nil: L("\(subject.name), page \(page + 1)")
        }
    }

    @MainActor
    init(_ file: SubjectFile, in subject: Subject, of files: SubjectFiles) {
        self.file = file
        self.subject = subject
        folder = files.writing(on: file, of: subject)
        page = folder.loadIndex().lastPage
        written = (try? folder.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    @MainActor
    static func load(from store: FolderStore) -> [LastOpened] {
        let folders = Dictionary(uniqueKeysWithValues: store.places.map { ($0.id, $0) })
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
