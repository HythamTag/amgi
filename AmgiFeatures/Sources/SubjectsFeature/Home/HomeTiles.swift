//
//  HomeTiles.swift
//  SubjectsFeature
//

import DecksFeature
import SwiftUI
import Theme

/// What lies in a folder: how much, and the first pages of it.
struct FolderInside {
    /// More would not fit on a tile.
    static let most = 3

    let documents: Int
    let notebooks: Int
    let first: [LastOpened]

    @MainActor
    init(_ subject: Subject, in store: FolderStore) {
        let contents = store.files.contents(of: subject)
        documents = contents.documents.count
        notebooks = contents.notebooks.count
        let lectures = contents.documents.filter { $0.folder.localizedCaseInsensitiveContains("lecture") }
        first = (lectures.isEmpty ? contents.documents + contents.notebooks : lectures).prefix(Self.most)
            .map { LastOpened($0, in: subject, of: store.files) }
    }

    var text: String {
        switch (documents, notebooks) {
        case (0, 0): L("Empty")
        case (_, 0): L("\(documents) PDFs")
        case (0, _): L("\(notebooks) notebooks")
        default: L("\(documents) PDFs") + ", " + L("\(notebooks) notebooks")
        }
    }
}

/// A folder with the pages in it, its exam and its goal.
struct FolderTile: View {
    let subject: Subject
    let settings: SubjectSettings
    let inside: FolderInside?
    var goal: GoalOutlook?
    var isRow = false

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if isRow {
                HomeRow(title: subject.name, detail: [exam, inside?.text, goal.flatMap(OutlookText.short)].compactMap(\.self).joined(separator: ", ")) {
                    Image(systemName: "folder.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(settings.tint.color(in: scheme))
                }
            } else {
                HomeCard(title: subject.name, detail: inside?.text ?? " ") {
                    pages
                } more: {
                    if let exam {
                        Label(exam, systemImage: "flag.checkered")
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    if let goal, let text = OutlookText.short(goal) {
                        Label(text, systemImage: goal.isReached ? "checkmark.circle.fill" : goal.isLate ? "exclamationmark.triangle.fill" : "target")
                            .amgiFont(.caption)
                            .foregroundStyle(goal.isReached ? palette.positive : goal.isLate ? palette.warning : palette.textSecondary)
                            .accessibilityIdentifier("home.goal")
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.folder.\(subject.name)")
    }

    /// Like papers that look out of a folder.
    @ViewBuilder
    private var pages: some View {
        let first = inside?.first ?? []
        ZStack {
            settings.tint.color(in: scheme).opacity(0.22)
            if first.isEmpty {
                Image(systemName: "folder.fill")
                    .amgiFont(.displayHero)
                    .foregroundStyle(settings.tint.color(in: scheme))
            } else {
                HStack(spacing: -AmgiSpacing.xxl) {
                    ForEach(first.indices, id: \.self) { index in
                        FilePicture(file: first[index].file, folder: first[index].folder, page: first[index].page, pixels: 320)
                            .frame(width: 88, height: 66, alignment: .top)
                            .background(palette.surfaceElevated)
                            .clipShape(.rect(cornerRadius: AmgiSpacing.xs))
                            .overlay { RoundedRectangle(cornerRadius: AmgiSpacing.xs).strokeBorder(palette.border) }
                            .rotationEffect(.degrees(Double(index * 2 - first.count + 1) * 4))
                            .zIndex(Double(first.count - index))
                    }
                }
            }
        }
        .overlay(alignment: .top) { settings.tint.color(in: scheme).frame(height: 5) }
    }

    private var exam: String? { settings.examDate.flatMap { ExamText.short($0) } }
}

/// The quick notes, beside the folders they can go to.
struct UnsortedTile: View {
    let count: Int
    var isRow = false

    @Environment(\.palette) private var palette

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
                HomeCard(title: L("Not Sorted"), detail: L("\(count) notes wait")) {
                    Image(systemName: "tray.full.fill")
                        .amgiFont(.displayHero)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(palette.surface)
                } more: {
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.unsorted")
    }
}

struct LastOpenedTile: View {
    let item: LastOpened
    var isRow = false

    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            if isRow {
                HomeRow(title: item.file.name, detail: item.detail) {
                    picture.clipShape(.rect(cornerRadius: AmgiSpacing.xs))
                        .overlay { RoundedRectangle(cornerRadius: AmgiSpacing.xs).strokeBorder(palette.border) }
                }
            } else {
                HomeCard(title: item.file.name, detail: item.detail) { picture } more: {
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var picture: some View { FilePicture(file: item.file, folder: item.folder, page: item.page, written: item.written, pixels: 480) }
}

/// A picture, and below it what it is.
private struct HomeCard<Picture: View, More: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let picture: Picture
    @ViewBuilder let more: More

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture
                .frame(height: 120, alignment: .top)
                .frame(maxWidth: .infinity)
                .background(palette.surface)
                .clipped()
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(title)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                Text(detail)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                more
            }
            .lineLimit(1)
            .padding(AmgiSpacing.md)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceElevated)
        .clipShape(.rect(cornerRadius: AmgiRadius.inset))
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
