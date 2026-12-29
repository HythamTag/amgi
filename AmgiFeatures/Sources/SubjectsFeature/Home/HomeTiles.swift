//
//  HomeTiles.swift
//  SubjectsFeature
//

import CoreGraphics
import DecksFeature
import SwiftUI
import Theme
import UI

/// How much lies in a folder.
struct FolderInside {
    let documents: Int
    let notebooks: Int

    @MainActor
    init(_ subject: Subject, in store: FolderStore) {
        let contents = store.files.contents(of: subject)
        documents = contents.documents.count
        notebooks = contents.notebooks.count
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

/// A folder as a book, with its exam and its goal below.
struct FolderTile: View {
    let subject: Subject
    let settings: SubjectSettings
    let inside: FolderInside?
    var goal: GoalOutlook?
    var isRow = false
    /// Three dots lie at its end.
    var hasMenu = false

    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            if isRow {
                HomeRow(hasMenu: hasMenu, title: subject.name, detail: [exam, inside?.text, goal.flatMap(OutlookText.short)].compactMap(\.self).joined(separator: ", ")) {
                    FolderMark(tint: settings.tint, height: 36)
                }
            } else {
                OnShelf(hasMenu: hasMenu, title: exam ?? inside?.text ?? " ", detail: exam == nil ? nil : inside?.text) {
                    BookCover(name: subject.name, tint: settings.tint)
                } more: {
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
        .accessibilityLabel([subject.name, exam, inside?.text, goal.flatMap(OutlookText.short)].compactMap(\.self).joined(separator: ", "))
        .accessibilityIdentifier("home.folder.\(subject.name)")
    }

    private var exam: String? { settings.examDate.flatMap { ExamText.short($0) } }
}

/// The quick notes, beside the folders they can go to.
struct UnsortedTile: View {
    let count: Int
    var isRow = false

    var body: some View {
        Group {
            if isRow {
                HomeRow(title: L("Not Sorted"), detail: L("\(count) notes wait")) { FolderMark(tint: FolderTint.gray, height: 36) }
            } else {
                OnShelf(title: L("\(count) notes wait"), detail: nil) {
                    BookCover(name: L("Not Sorted"), tint: FolderTint.gray, symbol: "tray.full")
                } more: {
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.unsorted")
    }
}

/// The page that was open last, as a sheet of paper.
struct LastOpenedTile: View {
    let item: LastOpened
    var isRow = false

    @Environment(\.palette) private var palette

    private static let shape = RoundedRectangle(cornerRadius: AmgiSpacing.xs, style: .continuous)

    var body: some View {
        Group {
            if isRow {
                HomeRow(title: item.file.name, detail: item.detail) {
                    picture.clipShape(Self.shape).overlay { Self.shape.strokeBorder(palette.border) }
                }
            } else {
                OnShelf(title: item.file.name, detail: item.detail) {
                    PaperPicture(file: item.file, folder: item.folder, page: item.page, written: item.written, height: 130)
                } more: {
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var picture: some View { FilePicture(file: item.file, folder: item.folder, page: item.page, written: item.written, pixels: 480) }
}

/// A thing, and below it what it is.
private struct OnShelf<Thing: View, More: View>: View {
    var hasMenu = false
    let title: String
    let detail: String?
    @ViewBuilder let thing: Thing
    @ViewBuilder let more: More

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
            thing
                .padding(.bottom, AmgiSpacing.md)
                .accessibilityHidden(true)
            Text(title)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .padding(.trailing, hasMenu ? AmgiSpacing.xl : 0)
            if let detail {
                Text(detail)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            more
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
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
