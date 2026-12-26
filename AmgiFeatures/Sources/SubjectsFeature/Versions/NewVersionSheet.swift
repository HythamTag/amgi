//
//  NewVersionSheet.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI
import UIKit

/// A file came that looks like a newer one of a lecture that is here already.
/// Nothing happens before someone says so.
struct NewVersionSheet: View {
    let version: NewVersion
    let subject: Subject
    let store: FolderStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var changes: VersionChanges?
    /// Old pages with something of the user's own on them.
    @State private var written: Set<Int> = []
    /// Old pages whose writing stays there.
    @State private var leaving: Set<Int> = []
    @State private var pictures = VersionPictures()
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if let changes {
                    Group {
                        overview(changes)
                        changedPages(changes)
                        others
                    }
                    .groupedRows()
                } else {
                    Section { ProgressView(L("Comparing the pages…")).frame(maxWidth: .infinity, minHeight: 88) }.groupedRows()
                }
            }
            .groupedPage()
            .navigationTitle(L("New Version of “\(version.old.name)”?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Keep Both")) {
                        store.change(subject) { $0.apart = ($0.apart ?? []).union([version.id]) }
                        dismiss()
                    }
                    .disabled(isWorking)
                        .accessibilityIdentifier("version.keepBoth")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Use the New One"), action: use)
                        .disabled(changes == nil || isWorking)
                        .accessibilityIdentifier("version.use")
                }
            }
            .navigationDestination(for: PageMatcher.Match.self) { match in
                VersionPagesView(
                    first: match, all: changes?.changed ?? [match], written: written, leaving: $leaving, pictures: pictures
                )
            }
        }
        .interactiveDismissDisabled(isWorking)
        .task { await compare() }
        .subjectError($error)
    }

    // MARK: Rows

    private func overview(_ changes: VersionChanges) -> some View {
        Section {
            row(L("\(changes.same) pages are the same"), detail: nil, symbol: "checkmark.circle.fill", color: palette.positive)
            if !changes.changed.isEmpty {
                row(L("\(changes.changed.count) pages changed"), detail: nil, symbol: "pencil.circle.fill", color: palette.warning)
            }
            if changes.added > 0 {
                row(L("\(changes.added) pages are new"), detail: nil, symbol: "plus.circle.fill", color: palette.accent)
            }
            if changes.gone > 0 {
                row(
                    L("\(changes.gone) pages are gone"), detail: L("With what you wrote on them, they stay in the old version."),
                    symbol: "minus.circle.fill", color: palette.textSecondary
                )
            }
        } header: {
            Text("The new one has \(changes.newCount) pages, yours has \(changes.oldCount).", bundle: .module)
        } footer: {
            if changes.isOther {
                Text("Only a few pages fit. Perhaps this is another document: then keep both.", bundle: .module)
            } else {
                Text("Your writing, highlights and cards move to the new pages. The old version stays in “Old Versions”, with everything you wrote. No PDF is ever changed.", bundle: .module)
            }
        }
    }

    @ViewBuilder
    private func changedPages(_ changes: VersionChanges) -> some View {
        // Those with writing need a look most.
        let changed = changes.changed.filter { written.contains($0.old) } + changes.changed.filter { !written.contains($0.old) }
        if !changed.isEmpty {
            Section {
                ForEach(changed, id: \.new) { match in
                    NavigationLink(value: match) {
                        row(
                            match.old == match.new ? L("Page \(match.new + 1)") : L("Page \(match.old + 1), now page \(match.new + 1)"),
                            detail: detail(match), symbol: "doc.text", color: palette.accent
                        )
                    }
                    .accessibilityIdentifier("version.page")
                }
            } header: {
                Text("Changed Pages", bundle: .module)
            }
        }
    }

    private func detail(_ match: PageMatcher.Match) -> String? {
        guard written.contains(match.old) else { return nil }
        return leaving.contains(match.old) ? L("Your writing stays on the old page") : L("Your writing moves along")
    }

    private var others: some View {
        Section {
            Button(L("Keep Only the Old One"), role: .destructive) {
                if store.delete(version.new, of: subject) { dismiss() }
            }
            .disabled(isWorking)
            .accessibilityIdentifier("version.keepOld")
        } footer: {
            Text("The new file goes to the Trash then.", bundle: .module)
        }
    }

    private func row(_ title: String, detail: String?, symbol: String, color: Color) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(title).foregroundStyle(palette.textPrimary)
                if let detail {
                    Text(detail)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    // MARK: Work

    private func compare() async {
        guard changes == nil else { return }
        do {
            pictures.prepare(version, of: subject, in: store.files)
            written = store.files.writtenPages(of: version.old, in: subject)
            changes = try await VersionChanges(from: version)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func use() {
        guard let changes else { return }
        isWorking = true
        Task {
            do {
                try await store.replace(version, changes, leaving: leaving, of: subject)
                dismiss()
            } catch {
                self.error = error.localizedDescription
                isWorking = false
            }
        }
    }
}

/// Files that came from somewhere else and look like a newer version.
struct NewVersionRows: View {
    let versions: [NewVersion]
    let onCompare: (NewVersion) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        if !versions.isEmpty {
            RowGroup {
                ForEach(versions) { version in
                    Button { onCompare(version) } label: {
                        HStack(spacing: AmgiSpacing.md) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .foregroundStyle(palette.accent)
                                .frame(width: 30)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                                Text("Is “\(version.new.name)” a new version of “\(version.old.name)”?", bundle: .module)
                                    .foregroundStyle(palette.textPrimary)
                                Text("See what is different, and take your writing along.", bundle: .module)
                                    .amgiFont(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("subjects.compareVersions")
                }
            }
        }
    }
}

/// An old and a new page beside each other, or below each other where there is
/// little room.
private struct VersionPagesView: View {
    let all: [PageMatcher.Match]
    let written: Set<Int>
    @Binding var leaving: Set<Int>
    let pictures: VersionPictures

    @Environment(\.palette) private var palette
    @State private var place: Int

    init(
        first: PageMatcher.Match, all: [PageMatcher.Match], written: Set<Int>, leaving: Binding<Set<Int>>, pictures: VersionPictures
    ) {
        self.all = all
        self.written = written
        _leaving = leaving
        self.pictures = pictures
        _place = State(initialValue: all.firstIndex(of: first) ?? 0)
    }

    private var match: PageMatcher.Match { all[place] }

    private var moves: Binding<Bool> {
        let page = match.old
        return Binding(get: { !leaving.contains(page) }, set: { if $0 { leaving.remove(page) } else { leaving.insert(page) } })
    }

    var body: some View {
        ScrollView {
            VStack(spacing: AmgiSpacing.lg) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: AmgiSpacing.lg) { pages(minWidth: 300) }
                    VStack(spacing: AmgiSpacing.lg) { pages(minWidth: 0) }
                }
                if written.contains(match.old) {
                    Toggle(isOn: moves) {
                        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                            Text("Move my writing to the new page", bundle: .module).foregroundStyle(palette.textPrimary)
                            Text("On the old page it stays too.", bundle: .module)
                                .amgiFont(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .padding(AmgiSpacing.md)
                    .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
                    .accessibilityIdentifier("version.move")
                }
            }
            .padding(AmgiSpacing.lg)
        }
        .background(palette.background)
        .navigationTitle(L("Changed page \(place + 1) of \(all.count)"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(L("Previous Page"), systemImage: "chevron.up") { place -= 1 }
                    .disabled(place == 0)
                Button(L("Next Page"), systemImage: "chevron.down") { place += 1 }
                    .disabled(place + 1 == all.count)
                    .accessibilityIdentifier("version.next")
            }
        }
    }

    @ViewBuilder
    private func pages(minWidth: CGFloat) -> some View {
        VersionPage(title: L("Yours, page \(match.old + 1)"), page: match.old, side: .old, pictures: pictures)
            .frame(minWidth: minWidth)
        VersionPage(
            title: L("New, page \(match.new + 1)"), page: match.new,
            side: .new(writingOf: moves.wrappedValue ? match.old : nil), pictures: pictures
        )
        .frame(minWidth: minWidth)
    }
}

private struct VersionPage: View {
    let title: String
    let page: Int
    let side: VersionPictures.Side
    let pictures: VersionPictures

    private struct Key: Hashable {
        let page: Int
        let side: VersionPictures.Side
    }

    @Environment(\.palette) private var palette
    @State private var picture: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text(title)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
            Group {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFit()
                } else {
                    palette.surface.aspectRatio(4 / 3, contentMode: .fit)
                }
            }
            .clipShape(.rect(cornerRadius: AmgiRadius.small))
            .overlay { RoundedRectangle(cornerRadius: AmgiRadius.small).strokeBorder(palette.border) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isImage)
        .task(id: Key(page: page, side: side)) { picture = await pictures.picture(of: page, side) }
    }
}

/// Draws the pages of both versions, the new ones with the writing that would
/// move to them.
@MainActor
final class VersionPictures {
    enum Side: Hashable {
        case old
        /// With the writing of this old page.
        case new(writingOf: Int?)
    }

    private struct Source {
        let version: NewVersion
        let index: WritingIndex
        let folder: WritingFolder
    }

    private let renderer = PageRenderer()
    private var source: Source?

    func prepare(_ version: NewVersion, of subject: Subject, in files: SubjectFiles) {
        let folder = files.writing(on: version.old, of: subject)
        source = Source(version: version, index: folder.loadIndex(), folder: folder)
    }

    func picture(of page: Int, _ side: Side, pixels: CGFloat = 1400) async -> UIImage? {
        guard let source else { return nil }
        switch side {
        case .old:
            return await renderer.page(
                page, of: source.version.old.url, with: source.index, in: source.folder, ink: source.folder.ink(.page(page)), pixels: pixels
            )
        case .new(let old):
            return await renderer.page(
                page, of: source.version.new.url, with: source.index.moved(old.map { [$0: page] } ?? [:]), in: source.folder,
                ink: old.flatMap { source.folder.ink(.page($0)) }, pixels: pixels
            )
        }
    }
}
