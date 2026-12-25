//
//  HomeTiles.swift
//  SubjectsFeature
//

import DecksFeature
import SwiftUI
import Theme
import UIKit

/// A folder with its exam, its cards of today and how far they are.
struct FolderTile: View {
    let subject: Subject
    let settings: SubjectSettings
    let due: Int
    let hasDeck: Bool
    let progress: CardProgress?
    var goal: GoalOutlook?
    var isRow = false

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize = 62.0

    var body: some View {
        Group {
            if isRow {
                HomeRow(title: subject.name, detail: [exam, cards, goal.flatMap(OutlookText.short)].compactMap(\.self).joined(separator: ", ")) {
                    Image(systemName: "folder.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(settings.tint.color(in: scheme))
                }
            } else {
                tile
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.folder.\(subject.name)")
    }

    private var tile: some View {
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
            if let progress, progress.total > 0 { CardProgressBar(progress: progress).frame(maxWidth: 140) }
            Text(cards)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
            if let goal, let text = OutlookText.short(goal) {
                Label(text, systemImage: goal.isReached ? "checkmark.circle.fill" : goal.isLate ? "exclamationmark.triangle.fill" : "flag.checkered")
                    .amgiFont(.caption)
                    .foregroundStyle(goal.isReached ? palette.positive : goal.isLate ? palette.warning : palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("home.goal")
            }
        }
        .padding(AmgiSpacing.md)
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    private var exam: String? { settings.examDate.flatMap { ExamText.short($0) } }

    private var cards: String {
        guard hasDeck else { return L("No cards yet") }
        return due == 0 ? L("Done for today") : L("\(due) cards today")
    }
}

/// The quick notes, beside the folders they can go to.
struct UnsortedTile: View {
    let count: Int
    var isRow = false

    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize = 62.0

    var body: some View {
        Group {
            if isRow {
                HomeRow(title: L("Not Sorted"), detail: L("\(count) notes wait")) {
                    Image(systemName: "tray.full.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(palette.textSecondary)
                }
            } else {
                tile
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.unsorted")
    }

    private var tile: some View {
        VStack(spacing: AmgiSpacing.sm) {
            Image(systemName: "tray.full.fill")
                .resizable()
                .scaledToFit()
                .frame(height: symbolSize)
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
            Text("Not Sorted", bundle: .module)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
            Text("\(count) notes wait", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .padding(AmgiSpacing.md)
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }
}

enum ExamText {
    /// Beside the date: how much time is left.
    static func left(_ exam: Date, now: Date = .now) -> String {
        switch HomeNumbers.days(until: exam, from: now) {
        case ..<0: L("over")
        case 0: L("today")
        case 1: L("tomorrow")
        case let days: L("\(days) days")
        }
    }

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

/// A file that was open lately and is still there.
struct LastOpened: Identifiable {
    let subject: Subject
    let file: SubjectFile
    let folder: WritingFolder
    /// Counted from zero.
    let page: Int

    var id: String { subject.id + "/" + file.id }

    @MainActor
    static func load(from store: FolderStore) -> [LastOpened] {
        let folders = Dictionary(uniqueKeysWithValues: store.places.map { ($0.id, $0) })
        var contents: [Subject.ID: SubjectContents] = [:]
        return store.recent.entries.compactMap { entry in
            guard let subject = folders[entry.folder] else { return nil }
            let inside = contents[subject.id] ?? store.files.contents(of: subject)
            contents[subject.id] = inside
            guard let file = inside.all.first(where: { $0.id == entry.file }) else { return nil }
            let folder = store.files.writing(on: file, of: subject)
            return LastOpened(subject: subject, file: file, folder: folder, page: folder.loadIndex().lastPage)
        }
    }
}

struct LastOpenedTile: View {
    let item: LastOpened
    var isRow = false

    @Environment(\.palette) private var palette
    @State private var picture: UIImage?

    var body: some View {
        Group {
            if isRow {
                HomeRow(title: item.file.name, detail: detail) {
                    if let picture {
                        Image(uiImage: picture)
                            .resizable()
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: AmgiSpacing.xs))
                            .overlay { RoundedRectangle(cornerRadius: AmgiSpacing.xs).strokeBorder(palette.border) }
                    } else {
                        Image(systemName: item.file.symbol).foregroundStyle(palette.accent)
                    }
                }
            } else {
                tile
            }
        }
        .accessibilityElement(children: .combine)
        .task(id: item.id) {
            picture = await PageRenderer().lastPage(of: item.file, in: item.folder, pixels: 480)
        }
    }

    private var tile: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFill()
                } else {
                    Image(systemName: item.file.symbol)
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
    }

    private var detail: String {
        switch item.file.kind {
        case .board: L("\(item.subject.name), board")
        case .map: L("\(item.subject.name), map")
        case .pages, nil: L("\(item.subject.name), page \(item.page + 1)")
        }
    }
}
