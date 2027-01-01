//
//  VideoPanel.swift
//  SubjectsFeature
//

import AppShared
import AVKit
import Handwriting
import SwiftUI
import Theme
import UI
import UniformTypeIdentifiers

private let videoBackdrop = Color.black

/// The video of a lecture. With it, for those who want it: what was said, when
/// each page comes, and the moments someone marked.
struct VideoPanel: View {
    /// How it lies in front of the slides or beside them.
    struct Window {
        let width: CGFloat
        /// At an edge, and not in front of the slides.
        let isDocked: Bool
        /// Its list has room beside the video.
        let isWide: Bool
        /// `nil` where nobody can move it.
        let onHand: ((WindowHand) -> Void)?
        let onHide: (() -> Void)?
    }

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
    let window: Window
    let captionHeight: CGFloat
    @Binding var showsCaptions: Bool
    let onCard: (LectureVideoModel.Moment) -> Void
    let onClose: () -> Void

    @State private var part = Part.words
    @State private var addsVideos = false
    @State private var choosesVideo = false
    /// A moment ago the time was marked.
    @State private var hasMarked = false
    @State private var isFullScreen = false
    @AppStorage(VideoLook.list) private var wantsList = false
    @AppStorage(VideoLook.transcriptOnRight) private var transcriptOnRight = true
    @AppStorage(VideoDock.key) private var dock = VideoDock.window
    @AppStorage(VideoLook.letters) private var letters = 0
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.video != nil {
                let layout = window.isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                // Use the available height when the picture is docked.
                let isFree = window.isDocked && (window.isWide || !wantsList)
                layout {
                    player(fillsHeight: isFree)
                    if wantsList {
                        content.dynamicTypeSize(shownSize).frame(width: window.isWide ? min(max(window.width * 0.36, 224), 320) : nil)
                    }
                }
            } else if model.isLooking {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                empty
            }
        }
        .background(palette.background)
        .task { await model.load() }
        .fileImporter(isPresented: $addsVideos, allowedContentTypes: Self.importTypes, allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): Task { await model.add(urls) }
            case .failure(let error): model.error = error.localizedDescription
            }
        }
        .sheet(isPresented: $choosesVideo) {
            VideoChoice(videos: model.found.others) { videos in Task { await model.choose(videos) } }
        }
        .fullScreenCover(isPresented: $isFullScreen) {
            FullScreenVideoPlayer(model: model, captionHeight: captionHeight) { isFullScreen = false }
        }
        .subjectError($model.error)
    }

    private static let importTypes: [UTType] = [.folder, .movie] + LectureVideos.captionTypes.compactMap { UTType(filenameExtension: $0) }

    private func isWriting() -> Bool { model.document.tools.isWriting }

    private func player(fillsHeight: Bool) -> some View {
        VStack(spacing: 0) {
            Group {
                if isFullScreen { videoBackdrop } else { screen }
            }
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil)
                .background(fillsHeight ? videoBackdrop : .clear)
            if captionHeight > 0 { VideoCaptionStrip(model: model, height: captionHeight) }
        }
    }

    /// What plays, or why it doesn't.
    @ViewBuilder
    private var screen: some View {
        if let problem = model.problem {
            VideoProblem(problem: problem, address: model.video?.url) { Task { await model.tryAgain() } }
        } else if let web = model.web {
            WebVideoView(video: web)
                .id(ObjectIdentifier(web))
                .accessibilityIdentifier("video.page")
        } else {
            // At an edge only its bar takes it away: a finger on the picture
            // is for the time and the sound.
            VideoPlayerView(player: model.player, isWriting: isWriting, onHand: window.isDocked ? nil : window.onHand)
                .accessibilityIdentifier("video.player")
        }
    }

    // MARK: Header

    private var hasRoomForActions: Bool { window.width >= (model.captions.hasCues ? 370 : 330) }

    private var header: some View {
        HStack(spacing: 0) {
            title
            Spacer(minLength: AmgiSpacing.xs)
            if model.video != nil {
                if hasRoomForActions { ForEach(availableActions, id: \.self) { button($0) } }
                if model.captions.hasCues { captionsButton }
                listButton
            }
            menu
            PanelCloseButton(L("Close Video"), action: onClose)
                .accessibilityIdentifier("video.close")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(palette.accent)
        .frame(height: VideoPlace.header)
        .padding(.leading, AmgiSpacing.md)
        .holdsWindow(isWriting: isWriting, onHand: window.onHand)
        .background {
            if let onHand = window.onHand {
                palette.surface.overlay { WindowGrip(isWriting: isWriting, onHand: onHand) }
                    .overlay(alignment: .top) {
                        // It says that this can be held. Below the slides the
                        // grip of the line is there already.
                        if !window.isDocked || dock != .bottom {
                            Capsule().fill(palette.textTertiary).frame(width: 36, height: 4).padding(.top, AmgiSpacing.xs).allowsHitTesting(false)
                        }
                    }
                    .accessibilityIdentifier("video.grip")
            } else {
                palette.surface
            }
        }
    }

    /// Its name leads to all videos of the lecture. After one of them has
    /// ended, the next one is here.
    @ViewBuilder
    private var title: some View {
        if let video = model.video {
            let next = model.hasEnded ? model.next : nil, count = model.found.videos.count
            Button {
                if let next { Task { await model.open(next) } } else { model.showsList = true }
            } label: {
                HStack(spacing: AmgiSpacing.xs) {
                    if next != nil { Image(systemName: "play.fill") }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(next.map { L("Next: \($0.title)") } ?? video.title)
                            .amgiFont(.bodyEmphasis)
                            .foregroundStyle(next == nil ? palette.textPrimary : palette.accent)
                        if count > 1, next == nil, let place = model.place {
                            Text("\(place + 1) of \(count)", bundle: .module)
                                .amgiFont(.micro, .monospacedDigits)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .lineLimit(1)
                    if next == nil { Image(systemName: "chevron.down").amgiFont(.captionBold) }
                }
                .frame(height: VideoPlace.header)
                .contentShape(.rect)
            }
            .accessibilityHint(next == nil ? L("Shows all videos of this lecture") : "")
            .accessibilityIdentifier("video.title")
            .popover(isPresented: $model.showsList, arrowEdge: .top) {
                VideoList(model: model, onFiles: { addsVideos = true }, onFolders: { choosesVideo = true }, onClose: { model.showsList = false })
            }
        } else {
            Text("Lecture Video", bundle: .module)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
        }
    }

    /// What people do again and again while they watch.
    private enum Action: CaseIterable {
        case card, mark, fullScreen
    }

    private var availableActions: [Action] {
        Action.allCases.filter { $0 != .fullScreen || model.problem == nil }
    }

    private func button(_ action: Action) -> some View {
        Button { perform(action) } label: {
            switch action {
            case .card: Label(L("New Card…"), systemImage: "rectangle.stack.badge.plus").headerSpot()
            case .mark: Label(L("Mark the Time"), systemImage: hasMarked ? "flag.fill" : "flag").headerSpot()
            case .fullScreen: Label(L("Full Screen"), systemImage: "arrow.up.left.and.arrow.down.right").headerSpot()
            }
        }
            .accessibilityIdentifier(action == .card ? "video.card" : action == .mark ? "video.mark" : "video.fullScreen")
    }

    private func perform(_ action: Action) {
        switch action {
        case .card:
            model.pause()
            onCard(model.moment(at: model.time))
        case .mark:
            model.mark(model.time)
            hasMarked = true
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                hasMarked = false
            }
        case .fullScreen:
            isFullScreen = true
        }
    }

    private var listButton: some View {
        Button { wantsList.toggle() } label: {
            Label(wantsList ? L("Hide List") : L("Show List"), systemImage: "list.bullet").headerSpot()
                .background { if wantsList { Circle().fill(palette.accentSoft).frame(width: 32, height: 32) } }
        }
        .accessibilityIdentifier("video.list")
    }

    private var captionsButton: some View {
        Button { showsCaptions.toggle() } label: {
            Label(showsCaptions ? L("Hide Subtitles") : L("Show Subtitles"), systemImage: showsCaptions ? "captions.bubble.fill" : "captions.bubble")
                .headerSpot()
                .background { if showsCaptions { Circle().fill(palette.accentSoft).frame(width: 32, height: 32) } }
        }
        .accessibilityIdentifier("video.captions")
    }

    private var menu: some View {
        Menu {
            if !hasRoomForActions, model.video != nil { Section { ForEach(availableActions, id: \.self) { button($0) } } }
            if let onHide = window.onHide {
                Section {
                    Picker(selection: $dock) {
                        ForEach(VideoDock.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                    } label: {
                        Label(L("Place"), systemImage: dock.symbol)
                    }
                    .pickerStyle(.menu)
                    Button(L("Hide the Video"), systemImage: "eye.slash", action: onHide)
                }
            }
            if model.video != nil, wantsList {
                Section(L("Transcript")) {
                    Toggle(L("Show on the Right When Wide"), isOn: $transcriptOnRight)
                }
                Section(L("Size of the Words")) {
                    ControlGroup {
                        Button(L("Smaller"), systemImage: "textformat.size.smaller") { letters -= 1 }.disabled(size(letters - 1) == shownSize)
                        Button(L("Larger"), systemImage: "textformat.size.larger") { letters += 1 }.disabled(size(letters + 1) == shownSize)
                    }
                }
            }
            if let video = model.video, !model.document.isNotebook {
                Section(L("Pages")) {
                    if !showsStartsNow { startsNow }
                    if !video.isLink {
                        Button(L("Find the Pages Again"), systemImage: "arrow.clockwise") { model.findSlides() }
                            .disabled(model.progress != nil)
                    }
                }
            }
        } label: {
            Label(L("More"), systemImage: "ellipsis").headerSpot()
        }
        .accessibilityIdentifier("video.menu")
    }

    // MARK: Letters

    private func size(_ letters: Int) -> DynamicTypeSize {
        let all = DynamicTypeSize.allCases, now = all.firstIndex(of: typeSize) ?? 0
        return all[min(max(now + letters, 0), all.count - 1)]
    }

    private var shownSize: DynamicTypeSize { size(letters) }

    // MARK: Pages

    private var startsNow: some View {
        Button(L("Page \(model.document.currentSlide + 1) Starts Now"), systemImage: "arrow.right.to.line") { model.setPageHere() }
            .accessibilityIdentifier("video.startsNow")
    }

    /// Nobody can look through a link for the pages. There the button is
    /// always in sight.
    private var showsStartsNow: Bool { model.video?.isLink == true && wantsList }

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
                Text(showsStartsNow ? L("Tap this at every new page, and your slides follow the video.") : L("Your pages are not in this video"))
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
            if showsStartsNow, model.progress == nil { startsNow.buttonStyle(.bordered).buttonBorderShape(.capsule).labelStyle(.titleOnly) }
        }
        .amgiFont(.captionBold)
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.bottom, AmgiSpacing.sm)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private var placeButton: some View {
        let page = model.document.currentSlide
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
            .lineLimit(1)
            .accessibilityIdentifier("video.pageStart")
        }
    }

    // MARK: Lists

    private var parts: [Part] {
        Part.allCases.filter { part in
            switch part {
            case .words: !model.captions.lines.isEmpty
            case .slides: !model.document.isNotebook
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
        VStack(spacing: 0) {
            pageRow
            slideList
        }
    }

    private var slideList: some View {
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
                HStack(spacing: 0) {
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
                    MoreMenu(for: ExamClock.text(time)) {
                        cardButton(at: time)
                        Button(L("Remove"), systemImage: "minus.circle", role: .destructive) { model.unmark(time) }
                    }
                }
                .contextMenu { cardButton(at: time) }
                .listRowBackground(palette.surface)
            }
            .onDelete { rows in rows.map { model.marks[$0] }.forEach(model.unmark) }
        }
        .listStyle(.plain)
    }

    private func cardButton(at time: Double) -> some View {
        Button(L("New Card…"), systemImage: "rectangle.stack.badge.plus") { onCard(model.moment(at: time)) }
    }

    private func label(of time: Double) -> String {
        if let line = model.captions.index(at: time) { return model.captions.lines[line].text }
        return model.slides.page(at: time).map { L("Page \($0 + 1)") } ?? ""
    }

    // MARK: Nothing here

    private var empty: some View {
        ContentUnavailableView {
            Label(model.missing == nil ? L("Watch the Lecture Beside Your Slides") : L("The Video Is Not There"), systemImage: "play.rectangle")
        } description: {
            if let missing = model.missing {
                Text("“\(missing)” was moved or renamed. Your slides, writing and cards are safe in the app.", bundle: .module)
            } else {
                Text("Choose the folder with your lecture videos once: every lecture finds its own, and they stay where they are. Or paste a link.", bundle: .module)
            }
        } actions: {
            Button(L("Choose a Folder or Video…")) { addsVideos = true }
                .buttonStyle(AmgiPrimaryButtonStyle())
                .accessibilityIdentifier("video.choose")
            if !model.found.others.isEmpty {
                Button(L("Look at the \(model.found.others.count) Videos That Are There")) { choosesVideo = true }
            }
            LinkField(model: model)
                .padding(.horizontal, AmgiSpacing.md)
                .padding(.vertical, AmgiSpacing.xs)
                .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.control))
                .frame(maxWidth: 360)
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
    @FocusState private var isTyping: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        let now = model.line, marks = model.marks
        VStack(spacing: 0) {
            HStack(spacing: AmgiSpacing.sm) {
                Image(systemName: "magnifyingglass").foregroundStyle(palette.textSecondary)
                TextField(L("Search what was said"), text: $search)
                    .focused($isTyping)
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
            .onChange(of: isTyping) { model.isSearching = isTyping }
            .onDisappear { model.isSearching = false }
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
            Button(L("New Card…"), systemImage: "rectangle.stack.badge.plus") { onCard(model.moment(at: line.start)) }
            Button(L("Mark the Time"), systemImage: "flag") { model.mark(line.start) }
        }
    }
}

/// In the place of the video. Someone can always watch it on its own page.
private struct VideoProblem: View {
    let problem: WebVideo.Problem
    let address: URL?
    let onTryAgain: () -> Void

    @Environment(\.openURL) private var openURL
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: AmgiSpacing.md) {
            Text(problem.text)
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
            HStack(spacing: AmgiSpacing.sm) {
                Button(L("Try Again"), action: onTryAgain)
                if let address { Button(L("Open in the Browser")) { openURL(address) } }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .amgiFont(.captionBold)
        }
        .padding(AmgiSpacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.surfaceElevated)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("video.problem")
    }
}

private extension View {
    /// A place in the header that a finger hits.
    func headerSpot() -> some View {
        imageScale(.large).frame(width: 40, height: VideoPlace.header).contentShape(.rect)
    }
}

/// Apple's player: speed, full screen, and all the usual gestures. In a window
/// the hand can hold it there too.
private struct VideoPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer
    let isWriting: () -> Bool
    let onHand: ((WindowHand) -> Void)?

    /// The time of the video is at the lower edge.
    func makeCoordinator() -> WindowHands { WindowHands(edge: 56) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        // Whoever goes to another app for a moment keeps on watching.
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        context.coordinator.add(to: controller.view)
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
        context.coordinator.isWriting = isWriting
        context.coordinator.onHand = onHand
    }
}

private struct FullScreenVideoPlayer: View {
    let model: LectureVideoModel
    let captionHeight: CGFloat
    let onClose: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                screen
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if captionHeight > 0 { VideoCaptionStrip(model: model, height: captionHeight) }
            }
            Button(L("Exit Full Screen"), systemImage: "xmark", action: onClose)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderedProminent)
                .padding(AmgiSpacing.lg)
                .accessibilityIdentifier("video.exitFullScreen")
        }
        .statusBarHidden(true)
        .background { videoBackdrop.ignoresSafeArea() }
    }

    @ViewBuilder
    private var screen: some View {
        if let problem = model.problem {
            ContentUnavailableView(problem.text, systemImage: "play.slash")
                .foregroundStyle(palette.onAccent)
        } else if let web = model.web {
            WebVideoView(video: web).id(ObjectIdentifier(web))
        } else {
            VideoPlayerView(player: model.player, isWriting: { false }, onHand: nil)
        }
    }
}

private struct VideoCaptionStrip: View {
    let model: LectureVideoModel
    let height: CGFloat

    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            if let word = model.subtitleWord {
                Text(verbatim: word.before)
                    + Text(verbatim: word.word).foregroundStyle(palette.accent)
                    + Text(verbatim: word.after)
            } else {
                Text(verbatim: model.subtitle ?? "")
            }
        }
        .amgiFont(.captionBold)
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .minimumScaleFactor(0.85)
        .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, AmgiSpacing.md)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(palette.surfaceElevated)
            .accessibilityIdentifier("video.subtitle")
            .accessibilityHidden(model.subtitle == nil)
    }

}
