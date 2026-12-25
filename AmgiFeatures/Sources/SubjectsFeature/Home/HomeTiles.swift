//
//  HomeTiles.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UIKit

/// A folder with its exam, its cards of today and how far they are.
struct FolderTile: View {
    let subject: Subject
    let settings: SubjectSettings
    let due: Int
    let hasDeck: Bool
    let progress: FolderProgress?

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize = 62.0

    var body: some View {
        VStack(spacing: AmgiSpacing.sm) {
            Image(systemName: "folder.fill")
                .resizable()
                .scaledToFit()
                .frame(height: symbolSize)
                .foregroundStyle(settings.tint.color(in: scheme))
                .accessibilityHidden(true)
            Text(subject.name)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let exam {
                Text(exam)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            if let progress, progress.total > 0 { ProgressBar(progress: progress) }
            Text(cards)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .padding(AmgiSpacing.md)
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.folder.\(subject.name)")
    }

    private var exam: String? { settings.examDate.flatMap { ExamText.short($0) } }

    private var cards: String {
        guard hasDeck else { return L("No cards yet") }
        return due == 0 ? L("Done for today") : L("\(due) cards today")
    }
}

enum ExamText {
    /// `nil` when the exam is over.
    static func short(_ exam: Date, now: Date = .now) -> String? {
        switch HomeNumbers.days(until: exam, from: now) {
        case ..<0: nil
        case 0: L("Exam today")
        case 1: L("Exam tomorrow")
        case let days: L("Exam in \(days) days")
        }
    }
}

/// Green is known, orange is being learned, the rest is new.
struct ProgressBar: View {
    let progress: FolderProgress

    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { space in
            HStack(spacing: 0) {
                palette.positive.frame(width: width(progress.known, in: space.size.width))
                palette.warning.frame(width: width(progress.learning, in: space.size.width))
                Spacer(minLength: 0)
            }
        }
        .frame(height: 6)
        .background(palette.border)
        .clipShape(.capsule)
        .frame(maxWidth: 140)
        .accessibilityElement()
        .accessibilityLabel(L("\(progress.known) known, \(progress.learning) learning, \(progress.total) in all"))
    }

    private func width(_ part: Int, in whole: CGFloat) -> CGFloat {
        whole * CGFloat(part) / CGFloat(max(progress.total, 1))
    }
}

/// A file that was open lately and is still there.
struct LastOpened: Identifiable {
    let subject: Subject
    let file: SubjectFile
    /// Counted from zero; notes have none.
    let page: Int?

    var id: String { subject.id + "/" + file.id }

    @MainActor
    static func load(from store: FolderStore) -> [LastOpened] {
        let folders = Dictionary(uniqueKeysWithValues: store.subjects.map { ($0.id, $0) })
        var contents: [Subject.ID: SubjectContents] = [:]
        return store.recent.entries.compactMap { entry in
            guard let subject = folders[entry.folder] else { return nil }
            let inside = contents[subject.id] ?? store.files.contents(of: subject)
            contents[subject.id] = inside
            guard let file = (inside.documents + inside.notes).first(where: { $0.id == entry.file }) else { return nil }
            let page = file.isNote ? nil : store.files.writing(on: file, of: subject).loadIndex().lastPage
            return LastOpened(subject: subject, file: file, page: page)
        }
    }
}

struct LastOpenedTile: View {
    let item: LastOpened

    @Environment(\.palette) private var palette
    @State private var picture: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFill()
                } else {
                    Image(systemName: item.file.isNote ? "square.and.pencil" : "doc.richtext")
                        .amgiFont(.displayHero)
                        .foregroundStyle(palette.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: 120, alignment: .top)
            .frame(maxWidth: .infinity)
            .background(palette.surface)
            .clipped()
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(item.file.name)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Text(detail)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .padding(AmgiSpacing.md)
        }
        .background(palette.surfaceElevated)
        .clipShape(.rect(cornerRadius: AmgiRadius.inset))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .task(id: item.id) {
            guard let page = item.page else { return }
            picture = await PageRenderer(url: item.file.url).image(page: page, pixels: 480)
        }
    }

    private var detail: String {
        item.page.map { L("\(item.subject.name), page \($0 + 1)") } ?? item.subject.name
    }
}
