//
//  VideoList.swift
//  SubjectsFeature
//

import AppShared
import CoreTransferable
import SwiftUI
import Theme
import UI

/// All videos of a lecture, and the one place for everything about them: which
/// one plays, what they are called, their order, and how others come to them.
struct VideoList: View {
    let model: LectureVideoModel
    /// It is closed by then. Two things can't open at once.
    let onFiles: () -> Void
    let onFolders: () -> Void
    let onClose: () -> Void

    @State private var renamed: LectureVideo?
    @State private var newName = ""
    @Environment(\.palette) private var palette

    private static let row: CGFloat = 62

    var body: some View {
        let videos = model.found.videos
        List {
            Section {
                ForEach(videos) { video in
                    VideoRow(video: video, notes: model.progress(of: video), isOpen: video.id == model.video?.id, onOpen: { open(video) }) {
                        Button(L("Rename…"), systemImage: "pencil") {
                            newName = video.title
                            renamed = video
                        }
                        if let place = videos.firstIndex(where: { $0.id == video.id }) {
                            if place > 0 { Button(L("Move Up"), systemImage: "arrow.up") { model.move(from: [place], to: place - 1) } }
                            if place < videos.count - 1 { Button(L("Move Down"), systemImage: "arrow.down") { model.move(from: [place], to: place + 2) } }
                        }
                        Button(L("Take Out of This Lecture"), systemImage: "minus.circle") { Task { await model.takeOut(video) } }
                    }
                }
                .onMove(perform: model.move)
                if let gone = model.takenOut { putBack(gone.name) }
            } header: {
                Text("Videos of This Lecture", bundle: .module)
            } footer: {
                if videos.count > 1 { Text("Hold one and drag it for another order, or use the three dots.", bundle: .module) }
            }
            .groupedRows()
            Section {
                Button(L("From Files…"), systemImage: "folder") { leave(for: onFiles) }
                    .accessibilityIdentifier("video.add.files")
                if !model.found.others.isEmpty {
                    Button(L("From Your Video Folders…"), systemImage: "list.and.film") { leave(for: onFolders) }
                        .accessibilityIdentifier("video.add.folders")
                }
                LinkField(model: model)
            } header: {
                Text("Add a Video", bundle: .module)
            } footer: {
                Text("A link can be a YouTube video or any page with a video. Several at once are fine too.", bundle: .module)
            }
            .groupedRows()
        }
        .groupedPage()
        .frame(idealWidth: 420, idealHeight: min(CGFloat(videos.count) * Self.row + 340, 620))
        .accessibilityIdentifier("video.videos")
        .alert(L("Name of This Video"), isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } }), presenting: renamed) { video in
            TextField(L("Name"), text: $newName)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Rename")) { model.rename(video, to: newName) }
        }
    }

    private func open(_ video: LectureVideo) {
        onClose()
        guard video.id != model.video?.id else { return }
        Task { await model.open(video) }
    }

    private func leave(for next: @escaping () -> Void) {
        onClose()
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            next()
        }
    }

    private func putBack(_ name: String) -> some View {
        HStack {
            Text("“\(name)” is not in this lecture any more", bundle: .module)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(2)
            Spacer(minLength: AmgiSpacing.sm)
            Button(L("Undo")) { Task { await model.putBack() } }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("video.putBack")
        }
        .amgiFont(.caption)
    }
}

/// One video: its name, and how far someone has come.
private struct VideoRow<Items: View>: View {
    let video: LectureVideo
    let notes: VideoNotes.Video
    let isOpen: Bool
    let onOpen: () -> Void
    @ViewBuilder let items: Items

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            Button(action: onOpen) {
                HStack(spacing: AmgiSpacing.md) {
                    Image(systemName: isOpen ? "checkmark" : video.isLink ? "link" : "play.rectangle")
                        .foregroundStyle(isOpen ? palette.accent : palette.textSecondary)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text(verbatim: video.title)
                            .amgiFont(isOpen ? .bodyEmphasis : .body)
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(2)
                        Text(verbatim: detail)
                            .amgiFont(.caption, .monospacedDigits)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            .accessibilityIdentifier("video.row.\(video.title)")
            Menu { items } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                    .accessibilityLabel(L("More for “\(video.title)”"))
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("video.row.more")
        }
    }

    private var detail: String {
        let site = video.isLink ? VideoLink.site(of: video.url) : nil
        // Its name is all that is known of it.
        return [site == video.title ? nil : site, notes.watched].compactMap(\.self).joined(separator: " · ")
    }
}

/// A place for a link. One tap pastes what was copied.
struct LinkField: View {
    let model: LectureVideoModel

    @State private var text = ""
    @State private var isWrong = false
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            HStack(spacing: AmgiSpacing.sm) {
                Image(systemName: "link").foregroundStyle(palette.accent).accessibilityHidden(true)
                TextField(L("Link to a video"), text: $text)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { add(text) }
                    .onChange(of: text) { isWrong = false }
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityIdentifier("video.link")
                if text.isEmpty {
                    PasteButton(payloadType: PastedLink.self) { all in add(all.map(\.text).joined(separator: "\n")) }
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .accessibilityIdentifier("video.link.paste")
                } else {
                    Button(L("Add")) { add(text) }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("video.link.add")
                }
            }
            if isWrong {
                Text("There is no video in this link. Open the video itself and copy its link.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("video.link.wrong")
            }
        }
        .amgiFont(.body)
        .frame(minHeight: 40)
    }

    private func add(_ words: String) {
        Task {
            isWrong = await !model.addLinks(in: words)
            text = isWrong ? words : ""
        }
    }
}

/// Some apps copy a link, others a text with a link in it.
private struct PastedLink: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (url: URL) in PastedLink(text: url.absoluteString) })
        ProxyRepresentation(importing: { (text: String) in PastedLink(text: text) })
    }
}

/// All videos that are there, when the names did not tell.
struct VideoChoice: View {
    let videos: [LectureVideo]
    let onChoose: ([LectureVideo]) -> Void

    @State private var search = ""
    @State private var chosen: Set<LectureVideo.ID> = []
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            List {
                ForEach(folders, id: \.name) { folder in
                    Section {
                        ForEach(folder.videos) { row($0) }
                    } header: {
                        Text(verbatim: folder.name)
                    }
                }
                .groupedRows()
            }
            .groupedPage()
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle(L("Which Videos Are of This Lecture?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(chosen.count > 1 ? L("Add \(chosen.count)") : L("Add")) {
                        dismiss()
                        onChoose(videos.filter { chosen.contains($0.id) })
                    }
                    .disabled(chosen.isEmpty)
                    .accessibilityIdentifier("video.choice.add")
                }
            }
        }
    }

    private func row(_ video: LectureVideo) -> some View {
        let isChosen = chosen.contains(video.id)
        return Button {
            if isChosen { chosen.remove(video.id) } else { chosen.insert(video.id) }
        } label: {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle").foregroundStyle(isChosen ? palette.accent : palette.textTertiary)
                Text(verbatim: video.name).foregroundStyle(palette.textPrimary)
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    /// In the order in which they were found.
    private var folders: [(name: String, videos: [LectureVideo])] {
        var all: [(name: String, videos: [LectureVideo])] = []
        for video in videos where search.isEmpty || video.name.localizedStandardContains(search) {
            let name = video.url.deletingLastPathComponent().lastPathComponent
            if let place = all.firstIndex(where: { $0.name == name }) { all[place].videos.append(video) } else { all.append((name, [video])) }
        }
        return all
    }
}
