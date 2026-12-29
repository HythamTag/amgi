//
//  StorageView.swift
//  SubjectsFeature
//

import AppCore
import AppShared
package import SwiftUI
import Theme
import UI
import UniformTypeIdentifiers

/// What takes space on the iPad, and what can go. Nothing goes by itself.
package struct StorageView<PictureCheck: View, EmptyCards: View, Repair: View>: View {
    private let store: FolderStore
    private let pictureCheck: PictureCheck
    private let emptyCards: EmptyCards
    private let repair: Repair

    @Environment(\.palette) private var palette
    @State private var use: StorageUse?
    @State private var videoFolders: [VideoFolders.Folder] = []
    @State private var choosesFolder = false
    @State private var passwordCount = 0
    @State private var error: String?

    /// - Parameters:
    ///   - pictureCheck: the page with pictures that no card shows.
    ///   - emptyCards: the page with cards that show nothing.
    ///   - repair: the page that checks the cards, or starts over.
    package init(
        store: FolderStore, @ViewBuilder pictureCheck: () -> PictureCheck, @ViewBuilder emptyCards: () -> EmptyCards,
        @ViewBuilder repair: () -> Repair
    ) {
        self.store = store
        self.pictureCheck = pictureCheck()
        self.emptyCards = emptyCards()
        self.repair = repair()
    }

    package var body: some View {
        List {
            Group {
                if let use {
                    if use.isTight { tight(use) }
                    overview(use)
                } else {
                    ProgressView(L("Counting…")).frame(maxWidth: .infinity, minHeight: 88)
                }
                roomSection
                folderSection
                if passwordCount > 0 { passwordSection }
                Section { NavigationLink(L("Check and Reset")) { repair }.accessibilityIdentifier("storage.repair") }
            }
            .groupedRows()
        }
        .groupedPage()
        .navigationTitle(L("Files and Space"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.moves) { await load() }
        .fileImporter(isPresented: $choosesFolder, allowedContentTypes: [.folder]) { result in
            do {
                try VideoFolders().add(result.get())
                videoFolders = VideoFolders().list
            } catch {
                self.error = error.localizedDescription
            }
        }
        .subjectError($error)
    }

    private func load() async {
        store.load()
        videoFolders = VideoFolders().list
        passwordCount = PDFPasswords.shared.keptCount
        use = await StorageUse.measured(
            subjects: store.files.root, cards: AccountStore.collectionRoot, documents: .documentsDirectory
        )
    }

    // MARK: Space

    private func tight(_ use: StorageUse) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text("This iPad Is Almost Full", bundle: .module)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                    Text("Only \(StorageUse.text(use.free ?? 0)) are free. Below you see what can go.", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(palette.warning)
            }
        }
    }

    private func overview(_ use: StorageUse) -> some View {
        Section {
            StorageBar(use: use)
                .padding(.vertical, AmgiSpacing.sm)
            ForEach(StorageUse.Kind.allCases.filter { use.bytes[$0, default: 0] > 0 }) { kind in
                LabeledContent {
                    Text(StorageUse.text(use.bytes[kind, default: 0])).monospacedDigit()
                } label: {
                    HStack(spacing: AmgiSpacing.sm) {
                        Circle().fill(kind.colour(palette)).frame(width: 10, height: 10).accessibilityHidden(true)
                        Text(kind.label)
                    }
                }
            }
        } header: {
            if let free = use.free {
                Text("The app takes \(StorageUse.text(use.total)). \(StorageUse.text(free)) are free on this iPad.", bundle: .module)
            } else {
                Text("The app takes \(StorageUse.text(use.total)).", bundle: .module)
            }
        }
        .accessibilityIdentifier("storage.overview")
    }

    // MARK: What can go

    private var roomSection: some View {
        Section {
            NavigationLink(L("Lecture Videos")) { LargeVideosView(store: store) }
                .accessibilityIdentifier("storage.videos")
            NavigationLink(L("Old Versions of Slides")) { OldVersionsView(store: store) }
                .accessibilityIdentifier("storage.oldVersions")
            NavigationLink(L("Pictures and Sounds Nobody Uses")) { pictureCheck }
            NavigationLink(L("Cards Without Content")) { emptyCards }
            NavigationLink { TrashView(store: store) } label: {
                LabeledContent(L("Trash"), value: store.trashCount == 0 ? L("Empty") : L("\(store.trashCount) things"))
            }
        } header: {
            Text("Make Room", bundle: .module)
        } footer: {
            Text("The app deletes nothing by itself. Only the Trash forgets things after 30 days.", bundle: .module)
        }
    }

    // MARK: Folders and passwords

    private var folderSection: some View {
        Section {
            ForEach(videoFolders) { folder in
                HStack(spacing: AmgiSpacing.md) {
                    Image(systemName: "folder")
                        .foregroundStyle(palette.accent)
                        .frame(width: 30)
                        .accessibilityHidden(true)
                    Text(folder.name ?? L("Not there now")).foregroundStyle(folder.name == nil ? palette.textSecondary : palette.textPrimary)
                    Spacer(minLength: 0)
                    MoreMenu(for: folder.name ?? L("Folder")) { forgetButton(folder) }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(L("Forget"), role: .destructive) { forget(folder) }
                }
                .contextMenu { forgetButton(folder) }
            }
            Button(L("Add a Folder…"), systemImage: "plus") { choosesFolder = true }
                .accessibilityIdentifier("storage.addFolder")
        } header: {
            Text("Where the App Looks for Videos", bundle: .module)
        } footer: {
            Text("The videos stay where they are and take no more space. Videos in the folder of a subject are always found.", bundle: .module)
        }
    }

    private func forgetButton(_ folder: VideoFolders.Folder) -> some View {
        Button(L("Forget This Folder"), systemImage: "minus.circle", role: .destructive) { forget(folder) }
    }

    private func forget(_ folder: VideoFolders.Folder) {
        VideoFolders().forget(folder)
        videoFolders = VideoFolders().list
    }

    private var passwordSection: some View {
        Section {
            Button(L("Forget the Passwords"), role: .destructive) {
                PDFPasswords.shared.forget()
                passwordCount = 0
            }
        } header: {
            Text("Passwords of PDFs", bundle: .module)
        } footer: {
            Text("The app remembers \(L("\(passwordCount) passwords")), only on this iPad.", bundle: .module)
        }
    }
}

private extension StorageUse.Kind {
    func colour(_ palette: Palette) -> Color {
        switch self {
        case .videos: palette.accent
        case .slides: palette.positive
        case .writing: palette.cardStateMature
        case .cards: palette.warning
        case .oldVersions: palette.info
        case .trash: palette.danger
        case .backups: palette.textTertiary
        }
    }
}

/// Everything the app has, side by side.
private struct StorageBar: View {
    let use: StorageUse

    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { space in
            HStack(spacing: 1) {
                ForEach(StorageUse.Kind.allCases.filter { use.bytes[$0, default: 0] > 0 }) { kind in
                    kind.colour(palette).frame(width: width(of: kind, in: space.size.width))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 14)
        .background(palette.separator)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }

    /// Small things are still seen.
    private func width(of kind: StorageUse.Kind, in width: CGFloat) -> CGFloat {
        guard use.total > 0 else { return 0 }
        let shown = CGFloat(use.bytes.values.count { $0 > 0 })
        let room = max(width - shown * 5, 0)
        return 4 + room * CGFloat(use.bytes[kind, default: 0]) / CGFloat(use.total)
    }
}

/// Videos are the largest files, and they are easy to get again.
private struct LargeVideosView: View {
    let store: FolderStore

    @Environment(\.palette) private var palette
    @State private var videos: [LargeFile]?
    @State private var deleted: LargeFile?
    @State private var error: String?

    var body: some View {
        List {
            if let videos, !videos.isEmpty {
                Section {
                    ForEach(videos) { video in
                        SizeRow(name: video.name, detail: video.folder, size: video.size, symbol: "play.rectangle") { deleted = video }
                    }
                } footer: {
                    Text("Slides, your writing and your cards stay when you delete a video.", bundle: .module)
                }
                .groupedRows()
            }
        }
        .groupedPage()
        .overlay {
            if videos?.isEmpty == true {
                ContentUnavailableView(
                    L("No Videos in Your Folders"), systemImage: "play.rectangle",
                    description: Text("Videos in other folders take no space in this app.", bundle: .module)
                )
            }
        }
        .navigationTitle(L("Lecture Videos"))
        .task { videos = await LargeFile.videos(in: store.files.root) }
        .alert(
            L("Delete “\(deleted?.name ?? "")”?"), isPresented: Binding(get: { deleted != nil }, set: { if !$0 { deleted = nil } }),
            presenting: deleted
        ) { video in
            Button(L("Delete for Good"), role: .destructive) { delete(video) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("The video is gone from this iPad then. It does not go to the Trash, because that would free no space. This can't be undone.", bundle: .module)
        }
        .subjectError($error)
    }

    private func delete(_ video: LargeFile) {
        do {
            try FileManager.default.removeItem(at: video.url)
            videos?.removeAll { $0.id == video.id }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Slides that newer ones took the place of, with what was written on them.
private struct OldVersionsView: View {
    private struct Item: Identifiable {
        let subject: Subject
        let file: SubjectFile
        let size: Int64

        var id: String { subject.id + "/" + file.id }
    }

    let store: FolderStore

    @State private var items: [Item] = []

    var body: some View {
        List {
            if !items.isEmpty {
                Section {
                    ForEach(items) { item in
                        SizeRow(name: item.file.name, detail: item.subject.name, size: item.size, symbol: "clock.arrow.circlepath") {
                            store.delete(item.file, of: item.subject)
                        }
                    }
                } footer: {
                    Text("They go to the Trash with what you wrote on them. Your writing is on the new version too, but for the pages that are gone.", bundle: .module)
                }
                .groupedRows()
            }
        }
        .groupedPage()
        .overlay {
            if items.isEmpty {
                ContentUnavailableView(
                    L("No Old Versions"), systemImage: "clock.arrow.circlepath",
                    description: Text("When you take a new version of a lecture, the old one stays here.", bundle: .module)
                )
            }
        }
        .navigationTitle(L("Old Versions of Slides"))
        .onAppear(perform: load)
        .onChange(of: store.moves) { load() }
    }

    private func load() {
        items = store.places.flatMap { subject in
            store.files.contents(of: subject).oldVersions.map { file in
                var size: Int64 = 0
                StorageUse.each(in: store.files.writing(on: file, of: subject).url) { size += $1 }
                size += Int64((try? file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                return Item(subject: subject, file: file, size: size)
            }
        }
        .sorted { $0.size > $1.size }
    }
}

private struct SizeRow: View {
    let name: String
    let detail: String
    let size: Int64
    let symbol: String
    let onDelete: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            Image(systemName: symbol)
                .foregroundStyle(palette.textSecondary)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(name).foregroundStyle(palette.textPrimary)
                Text(detail)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer(minLength: 0)
            Text(size.formatted(.byteCount(style: .file)))
                .monospacedDigit()
                .foregroundStyle(palette.textSecondary)
            Button(L("Delete"), systemImage: "trash", role: .destructive, action: onDelete)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: 44, minHeight: 44)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) { Button(L("Delete"), role: .destructive, action: onDelete) }
    }
}

/// On Home, only when there is hardly any space left: then writing could get
/// lost.
struct StorageHint: View {
    let onOpen: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(palette.warning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text("This iPad Is Almost Full", bundle: .module)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                    Text("See what takes space, and make room.", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(AmgiSpacing.md)
            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.card))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.storage")
    }
}
