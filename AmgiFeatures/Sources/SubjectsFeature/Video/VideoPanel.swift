//
//  VideoPanel.swift
//  SubjectsFeature
//

import AppShared
import AVKit
import SwiftUI
import Theme
import UI
import UniformTypeIdentifiers

/// The lecture beside its slides: the video, and below it what was said, when
/// each page comes, and the moments someone marked.
struct VideoPanel: View {
    private enum Part: CaseIterable {
        case words, slides, marks

        var title: String {
            switch self {
            case .words: L("What Was Said")
            case .slides: L("Pages")
            case .marks: L("Marked")
            }
        }
    }

    @Bindable var model: LectureVideoModel
    let onCard: (LectureVideoModel.Moment) -> Void
    let onClose: () -> Void

    @State private var part = Part.words
    @State private var addsVideos = false
    @State private var choosesVideo = false
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.video != nil {
                VideoPlayerView(player: model.player)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .accessibilityIdentifier("video.player")
                // Not at the lower edge, where the pens can lie over them.
                actions
                pageRow
                Divider()
                content
            } else if model.isLooking {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                empty
            }
        }
        .background(palette.background)
        .task { await model.load() }
        .fileImporter(isPresented: $addsVideos, allowedContentTypes: [.folder, .movie], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): Task { await model.add(urls) }
            case .failure(let error): model.error = error.localizedDescription
            }
        }
        .sheet(isPresented: $choosesVideo) {
            VideoChoice(videos: model.found.others) { video in Task { await model.choose(video) } }
        }
        .subjectError($model.error)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: AmgiSpacing.sm) {
            Menu {
                Section {
                    ForEach(model.found.videos) { video in
                        Button { Task { await model.open(video) } } label: {
                            Label(video.title, systemImage: video == model.video ? "checkmark" : "play.rectangle")
                        }
                    }
                }
                Section {
                    if !model.found.others.isEmpty {
                        Button(L("Another Video…"), systemImage: "list.and.film") { choosesVideo = true }
                    }
                    Button(L("Choose a Folder or Video…"), systemImage: "folder") { addsVideos = true }
                }
                if model.video != nil, !model.document.isNotebook {
                    Section(L("Pages")) {
                        Button(L("Page \(model.document.currentPage + 1) Starts Now"), systemImage: "arrow.right.to.line") { model.setPageHere() }
                        Button(L("Find the Pages Again"), systemImage: "arrow.clockwise") { model.findSlides() }
                            .disabled(model.progress != nil)
                    }
                }
            } label: {
                HStack(spacing: AmgiSpacing.xs) {
                    Text(model.video?.title ?? L("Lecture Video"))
                        .amgiFont(.bodyEmphasis)
                        .lineLimit(1)
                    Image(systemName: "chevron.down").imageScale(.small)
                }
                .foregroundStyle(palette.textPrimary)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .accessibilityIdentifier("video.menu")
            Spacer(minLength: 0)
            Button(L("Close Video"), systemImage: "xmark.circle.fill", action: onClose)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .accessibilityIdentifier("video.close")
        }
        .padding(.leading, AmgiSpacing.lg)
        .padding(.trailing, AmgiSpacing.sm)
        .background(palette.surface)
    }

    // MARK: Pages

    /// Either the way to the page of the video, or the video of this page.
    @ViewBuilder
    private var pageRow: some View {
        HStack(spacing: AmgiSpacing.sm) {
            if let progress = model.progress {
                ProgressView(value: progress) {
                    Text("Finding your pages in the video", bundle: .module).amgiFont(.caption)
                }
                .foregroundStyle(palette.textSecondary)
            } else if !model.slides.contains(where: { $0.page != nil }) {
                Text("Your pages are not in this video", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Toggle(isOn: Binding(get: { model.follows }, set: { model.follows = $0 })) {
                    Text("Slides Follow", bundle: .module)
                }
                .toggleStyle(.button)
                .buttonBorderShape(.capsule)
                .accessibilityIdentifier("video.follows")
                Spacer(minLength: 0)
                placeButton
            }
        }
        .amgiFont(.captionBold)
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.sm)
        .frame(minHeight: 52)
    }

    @ViewBuilder
    private var placeButton: some View {
        let page = model.document.currentPage
        if let other = model.otherPage, model.isPlaying {
            Button(L("Go to Page \(other + 1)")) { model.document.show(page: other) }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .accessibilityIdentifier("video.goToPage")
        } else if let start = model.start(of: page) {
            Button { Task { await model.go(toStartOf: page) } } label: {
                if start.video == model.video {
                    Text("Page \(page + 1) starts at \(ExamClock.text(start.time))", bundle: .module)
                } else {
                    Text("Page \(page + 1) is in \(start.video.title)", bundle: .module)
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .monospacedDigit()
            .accessibilityIdentifier("video.pageStart")
        }
    }

    // MARK: Lists

    private var parts: [Part] {
        Part.allCases.filter { part in
            switch part {
            case .words: !model.captions.lines.isEmpty
            case .slides: model.slides.contains { $0.page != nil }
            case .marks: !model.marks.isEmpty
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        let parts = parts, shown = parts.contains(part) ? part : parts.first
        VStack(spacing: 0) {
            if parts.count > 1 {
                Picker(L("Show"), selection: Binding(get: { shown ?? .words }, set: { part = $0 })) {
                    ForEach(parts, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, AmgiSpacing.lg)
                .padding(.vertical, AmgiSpacing.sm)
                .accessibilityIdentifier("video.part")
            }
            switch shown {
            case .words: VideoWords(model: model, onCard: onCard)
            case .slides: slides
            case .marks: marks
            case nil:
                Text("Put the subtitles (SRT or VTT) beside the video, and you can read and search what was said.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(AmgiSpacing.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var slides: some View {
        List(Array(model.slides.enumerated()), id: \.offset) { _, slide in
            if let page = slide.page {
                Button { model.jump(to: slide.time) } label: {
                    HStack(spacing: AmgiSpacing.md) {
                        SlidePicture(file: model.document.file, page: page)
                        Text("Page \(page + 1)", bundle: .module).foregroundStyle(palette.textPrimary)
                        Spacer(minLength: 0)
                        Text(ExamClock.text(slide.time))
                            .monospacedDigit()
                            .foregroundStyle(palette.textSecondary)
                    }
                    .amgiFont(.body)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .listRowBackground(palette.surface)
            }
        }
        .listStyle(.plain)
    }

    private var marks: some View {
        List {
            ForEach(model.marks, id: \.self) { time in
                Button { model.jump(to: time) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.md) {
                        Text(ExamClock.text(time))
                            .monospacedDigit()
                            .foregroundStyle(palette.accent)
                        Text(verbatim: label(of: time))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(3)
                    }
                    .amgiFont(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .contextMenu { Button(L("Card From This"), systemImage: "rectangle.stack.badge.plus") { onCard(model.moment(at: time)) } }
                .listRowBackground(palette.surface)
            }
            .onDelete { rows in rows.map { model.marks[$0] }.forEach(model.unmark) }
        }
        .listStyle(.plain)
    }

    private func label(of time: Double) -> String {
        if let line = model.captions.index(at: time) { return model.captions.lines[line].text }
        return model.slides.page(at: time).map { L("Page \($0 + 1)") } ?? ""
    }

    // MARK: Actions

    private var actions: some View {
        HStack(spacing: AmgiSpacing.sm) {
            Button {
                model.player.pause()
                onCard(model.moment(at: model.time))
            } label: {
                Label(L("Card From This"), systemImage: "rectangle.stack.badge.plus").frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("video.card")
            Button { model.mark(model.time) } label: {
                Label(L("Mark the Time"), systemImage: "flag").frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("video.mark")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .amgiFont(.captionBold)
        .lineLimit(1)
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.sm)
        .background(palette.surface)
    }

    // MARK: Nothing here

    private var empty: some View {
        ContentUnavailableView {
            Label(model.missing == nil ? L("Watch the Lecture Beside Your Slides") : L("The Video Is Not There"), systemImage: "play.rectangle")
        } description: {
            if let missing = model.missing {
                Text("“\(missing)” was moved or renamed. Your slides, writing and cards are safe in the app.", bundle: .module)
            } else {
                Text("Choose the folder with your lecture videos once. They stay where they are, and every lecture finds its own.", bundle: .module)
            }
        } actions: {
            Button(L("Choose a Folder or Video…")) { addsVideos = true }
                .buttonStyle(AmgiPrimaryButtonStyle())
                .accessibilityIdentifier("video.choose")
            if !model.found.others.isEmpty {
                Button(L("Look at the \(model.found.others.count) Videos That Are There")) { choosesVideo = true }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

/// What was said, line by line. It runs along until someone scrolls.
private struct VideoWords: View {
    let model: LectureVideoModel
    let onCard: (LectureVideoModel.Moment) -> Void

    @State private var search = ""
    @State private var isReading = false
    @Environment(\.palette) private var palette

    var body: some View {
        let now = model.line, marks = model.marks
        VStack(spacing: 0) {
            HStack(spacing: AmgiSpacing.sm) {
                Image(systemName: "magnifyingglass").foregroundStyle(palette.textSecondary)
                TextField(L("Search what was said"), text: $search)
                    .accessibilityIdentifier("video.search")
                if !search.isEmpty {
                    Button(L("Clear"), systemImage: "xmark.circle.fill") { search = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .amgiFont(.body)
            .padding(.horizontal, AmgiSpacing.md)
            .frame(minHeight: 40)
            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.control))
            .padding(.horizontal, AmgiSpacing.lg)
            .padding(.vertical, AmgiSpacing.sm)
            let lines = model.captions.found(search)
            if lines.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                ScrollViewReader { place in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(lines) { line in
                                row(line, isNow: line.id == now, isMarked: marks.contains { $0 >= line.start && $0 < max(line.end, line.start + 1) })
                            }
                        }
                        .padding(.horizontal, AmgiSpacing.sm)
                    }
                    .onScrollPhaseChange { _, phase in if phase == .interacting { isReading = true } }
                    .onChange(of: now, initial: true) { _, now in
                        guard !isReading, search.isEmpty, let now else { return }
                        withAnimation(AmgiMotion.standard) { place.scrollTo(now, anchor: .center) }
                    }
                    .overlay(alignment: .bottom) {
                        if isReading, search.isEmpty, let now {
                            Button(L("Back to Now"), systemImage: "arrow.down.to.line") {
                                isReading = false
                                withAnimation(AmgiMotion.standard) { place.scrollTo(now, anchor: .center) }
                            }
                            .buttonStyle(.amgiProminent)
                            .buttonBorderShape(.capsule)
                            .amgiFont(.captionBold)
                            .padding(AmgiSpacing.md)
                            .accessibilityIdentifier("video.now")
                        }
                    }
                }
            }
        }
    }

    private func row(_ line: Captions.Line, isNow: Bool, isMarked: Bool) -> some View {
        Button {
            isReading = false
            model.jump(to: line.start)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.md) {
                Text(ExamClock.text(line.start))
                    .amgiFont(.caption, .monospacedDigits)
                    .foregroundStyle(isNow ? palette.accent : palette.textSecondary)
                    .frame(minWidth: 52, alignment: .leading)
                Text(verbatim: line.text)
                    .amgiFont(isNow ? .bodyEmphasis : .body)
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isMarked {
                    Image(systemName: "flag.fill")
                        .foregroundStyle(palette.warning)
                        .accessibilityLabel(L("Marked"))
                }
            }
            .padding(.horizontal, AmgiSpacing.sm)
            .padding(.vertical, AmgiSpacing.sm)
            .background(isNow ? palette.accentSoft : palette.background, in: .rect(cornerRadius: AmgiRadius.small))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .id(line.id)
        .contextMenu {
            Button(L("Card From This"), systemImage: "rectangle.stack.badge.plus") { onCard(model.moment(at: line.start)) }
            Button(L("Mark the Time"), systemImage: "flag") { model.mark(line.start) }
        }
    }
}

/// All videos that are there, when the names did not tell.
private struct VideoChoice: View {
    let videos: [LectureVideo]
    let onChoose: (LectureVideo) -> Void

    @State private var search = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            List(videos.filter { search.isEmpty || $0.name.localizedStandardContains(search) }) { video in
                Button {
                    dismiss()
                    onChoose(video)
                } label: {
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text(verbatim: video.name).foregroundStyle(palette.textPrimary)
                        Text(verbatim: video.url.deletingLastPathComponent().lastPathComponent)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .groupedRows()
            }
            .groupedPage()
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle(L("Which Video Is It?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } } }
        }
    }
}

/// Apple's player: speed, full screen, and all the usual gestures.
private struct VideoPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        // Whoever goes to another app for a moment keeps on watching.
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
}

/// The pages, and the video on the wider side of what is left.
struct VideoSplit<Pages: View>: View {
    let video: LectureVideoModel?
    /// On an iPhone there is no room for three things.
    let isHidden: Bool
    let size: CGSize
    let onCard: (LectureVideoModel.Moment) -> Void
    let onClose: () -> Void
    @ViewBuilder let pages: Pages

    /// What the video takes away from the pages, on the right or below.
    static func room(in size: CGSize) -> EdgeInsets {
        size.width > size.height
            ? EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: min(max(size.width * 0.36, 320), 520))
            : EdgeInsets(top: 0, leading: 0, bottom: size.height * 0.55, trailing: 0)
    }

    var body: some View {
        let isWide = size.width > size.height, room = Self.room(in: size)
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            pages
            if let video, !isHidden {
                Divider()
                VideoPanel(model: video, onCard: onCard, onClose: onClose)
                    .frame(width: isWide ? room.trailing : nil, height: isWide ? nil : room.bottom)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("video.panel")
            }
        }
    }
}
