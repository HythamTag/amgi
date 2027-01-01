//
//  LectureVideoModel.swift
//  SubjectsFeature
//

import AppShared
import AVFoundation
import Foundation
import Handwriting
import Observation
import SwiftUI
import Theme

/// The video of a lecture beside its slides.
@Observable @MainActor
final class LectureVideoModel: Identifiable {
    /// One moment of the lecture, for a card.
    struct Moment {
        let page: Int
        let words: String
    }

    private static let speedKey = "subjects.videoSpeed"

    let document: DocumentModel
    private(set) var isLooking = true
    private(set) var found = LectureVideos()
    private(set) var video: LectureVideo?
    /// Shows a video of the internet. `nil` while Apple's player does.
    private(set) var web: WebVideo?
    /// Why it doesn't play.
    private(set) var problem: WebVideo.Problem?
    private(set) var hasEnded = false
    /// What was taken out of the list a moment ago.
    private(set) var takenOut: (name: String, before: VideoNotes)?
    /// The list of all its videos is open.
    var showsList = false
    /// Someone types what they look for in the words.
    var isSearching = false
    private(set) var captions = Captions()
    /// The active subtitle and the sentence highlighted in the transcript.
    private(set) var subtitle: String?
    private(set) var subtitleWord: Captions.WordHighlight?
    private(set) var line: Int?
    /// The page on screen in the video.
    private(set) var shownPage: Int?
    private(set) var isPlaying = false
    /// How far the search for the slides is. `nil` when nobody searches.
    private(set) var progress: Double?
    private(set) var notes: VideoNotes
    var error: String?

    /// Seconds from the start. The views update when a cue, line or page changes.
    @ObservationIgnored private(set) var time = 0.0
    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored private var folders: OpenVideoFolders?
    @ObservationIgnored private var pile = VideoPile()
    @ObservationIgnored private var watch: Any?
    @ObservationIgnored private var opening = UUID()
    @ObservationIgnored private var loading = UUID()
    @ObservationIgnored private var search: Task<Void, Never>?
    /// The page the video showed at the last look.
    @ObservationIgnored private var lastPage: Int?
    @ObservationIgnored private var savedAt = 0.0

    init(document: DocumentModel) {
        self.document = document
        notes = document.folder.loadVideo()
        let speed = UserDefaults.standard.float(forKey: Self.speedKey)
        player.defaultRate = speed > 0 ? speed : 1
    }

    // MARK: Finding videos

    func load() async {
        let request = UUID()
        loading = request
        isLooking = true
        defer { if loading == request { isLooking = false } }
        let folders = VideoFolders().open()
        let newPile = await VideoPile.around(document, folders: folders.urls)
        guard loading == request, !Task.isCancelled else { return }
        self.folders = folders
        pile = newPile
        arrange()
        Task { await findNames() }
        if let video, self.found.videos.contains(where: { $0.id == video.id }) {
            await refreshCaptions(for: video)
            return
        }
        if let start = document.startsVideo {
            document.startsVideo = nil
            showsList = start.isAdding && !found.videos.isEmpty
            if let wanted = found.videos.first(where: { $0.name == start.name }) {
                await open(wanted, at: start.time)
                if start.time != nil, let page = shownPage { document.show(page: page) }
                return
            }
        }
        await openLast()
    }

    private func openLast() async {
        if let next = found.videos.first(where: { $0.name == notes.last }) ?? found.videos.first { await open(next) }
    }

    /// The list again, after something in it changed.
    private func arrange() {
        found = LectureVideos(for: document.file.name, in: pile, notes: notes)
        if let video, let same = found.videos.first(where: { $0.id == video.id }), same != video { self.video = same }
    }

    /// The name of a video that was here before and is gone now.
    var missing: String? {
        guard video == nil, !isLooking, let last = notes.last, !notes.removed.contains(last) else { return nil }
        return notes.names[last] ?? last
    }

    // MARK: The list

    func add(_ urls: [URL]) async {
        var names: [String] = []
        do {
            for url in urls {
                try VideoFolders().add(url)
                // Someone who points at a video means this lecture.
                if LectureVideos.types.contains(url.pathExtension.lowercased()) { names.append(url.deletingPathExtension().lastPathComponent) }
            }
        } catch {
            self.error = error.localizedDescription
        }
        if !names.isEmpty { pick(names) }
        await load()
    }

    func choose(_ videos: [LectureVideo]) async {
        guard !videos.isEmpty else { return }
        pick(videos.map(\.name))
        arrange()
        await openLast()
    }

    private func pick(_ names: [String]) {
        // Those that were found by themselves stay with it.
        let before = notes.picked.isEmpty ? found.videos.filter { !$0.isLink }.map(\.name) : notes.picked
        notes.picked = before.filter { !names.contains($0) } + names
        notes.removed.removeAll { names.contains($0) }
        stop()
        notes.last = names.first
        save()
    }

    /// - Returns: `false` when there is no link in it.
    func addLinks(in text: String) async -> Bool {
        let new = VideoLink.found(in: text)
        guard let first = new.first else { return false }
        for one in new where !notes.links.contains(where: { $0.address == one.link.address }) {
            notes.links.append(one.link)
            if let start = one.start { notes.videos[one.link.address.absoluteString, default: .init()].position = start }
        }
        stop()
        notes.last = first.link.address.absoluteString
        save()
        arrange()
        Task { await findNames() }
        await openLast()
        return true
    }

    /// The name that a link has on its own page.
    private func findNames() async {
        for link in notes.links where link.name == nil {
            guard let question = link.question, let (data, _) = try? await URLSession.shared.data(from: question), let found = VideoLink.name(in: data) else { continue }
            name(link.address, found)
        }
    }

    private func name(_ address: URL, _ name: String) {
        guard let place = notes.links.firstIndex(where: { $0.address == address }), notes.links[place].name != name else { return }
        notes.links[place].name = name
        save()
        arrange()
    }

    /// Without a new name it gets its old one back.
    func rename(_ video: LectureVideo, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        notes.names[video.name] = name.isEmpty ? nil : name
        save()
        arrange()
    }

    func move(from places: IndexSet, to place: Int) {
        var names = found.videos.map(\.name)
        names.move(fromOffsets: places, toOffset: place)
        notes.order = names
        save()
        arrange()
    }

    /// Out of this lecture. The video itself stays where it is.
    func takeOut(_ video: LectureVideo) async {
        takenOut = (video.title, notes)
        let isOpen = self.video?.id == video.id
        if isOpen { stop() }
        notes.links.removeAll { $0.address == video.url }
        notes.picked.removeAll { $0 == video.name }
        if !video.isLink { notes.removed.append(video.name) }
        save()
        arrange()
        if isOpen { await openLast() }
    }

    func putBack() async {
        guard let before = takenOut?.before else { return }
        takenOut = nil
        // What was watched since then stays.
        notes.links = before.links
        notes.picked = before.picked
        notes.removed = before.removed
        save()
        arrange()
        if video == nil { await openLast() }
    }

    func progress(of video: LectureVideo) -> VideoNotes.Video { notes.videos[video.name] ?? .init() }

    /// Its place in the list, counted from zero.
    var place: Int? { video.flatMap { now in found.videos.firstIndex { $0.id == now.id } } }

    /// The part after this one.
    var next: LectureVideo? {
        guard let place, place + 1 < found.videos.count else { return nil }
        return found.videos[place + 1]
    }

    // MARK: Playing

    /// Nothing plays any more, and it is kept where it was.
    private func stop() {
        guard video != nil else { return }
        save()
        search?.cancel()
        progress = nil
        if let watch { player.removeTimeObserver(watch) }
        watch = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        web?.close()
        web = nil
        video = nil
        captions = Captions()
        subtitle = nil
        subtitleWord = nil
        line = nil
        isPlaying = false
    }

    func open(_ new: LectureVideo, at start: Double? = nil) async {
        stop()
        video = new
        problem = nil
        hasEnded = false
        lastPage = nil
        notes.last = new.name
        let start = start ?? notes.videos[new.name]?.start ?? 0
        time = start
        opening = UUID()
        // A video is heard also when the iPad is set to silent.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        if new.site == .film { show(film: new, at: start) } else { show(page: new, at: start) }
        await refreshCaptions(for: new)
    }

    private func refreshCaptions(for video: LectureVideo) async {
        let request = opening
        let read = if let file = video.captions { await Self.read(file) } else { Captions() }
        guard !Task.isCancelled, opening == request, self.video?.id == video.id,
              self.video?.captions == video.captions, captions != read
        else { return }
        captions = read
        place(at: time)
        if let item = player.currentItem { watchPlayback(of: item) }
    }

    /// Once more, after there was no internet.
    func tryAgain() async {
        guard let video else { return }
        await open(video)
    }

    private func show(film new: LectureVideo, at start: Double) {
        let item = AVPlayerItem(url: new.url)
        player.replaceCurrentItem(with: item)
        seek(to: start)
        watchPlayback(of: item)
        if new.isLink {
            // Nobody looks through a whole video on the internet for pages.
            Task { [weak self] in
                for _ in 0..<80 where item.status == .unknown { try? await Task.sleep(for: .milliseconds(250)) }
                guard let self, self.player.currentItem === item, item.status != .readyToPlay else { return }
                self.problem = (item.error as? URLError)?.code == .notConnectedToInternet ? .noInternet : .gone
            }
        } else if notes.videos[new.name]?.slides == nil || notes.videos[new.name]?.pageCount != document.printedCount {
            findSlides()
        }
    }

    private func watchPlayback(of item: AVPlayerItem) {
        if let watch { player.removeTimeObserver(watch) }
        let itemID = ObjectIdentifier(item)
        let interval = CMTime(seconds: captions.hasCues ? 0.1 : 0.5, preferredTimescale: 600)
        watch = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, let current = self.player.currentItem, ObjectIdentifier(current) == itemID else { return }
                self.tick(time.seconds, length: current.duration.seconds, isPlaying: self.player.rate > 0)
            }
        }
    }

    private func show(page new: LectureVideo, at start: Double) {
        place(at: start)
        lastPage = shownPage
        let web = WebVideo(new.site, at: start)
        web.onMoment = { [weak self] in self?.tick($0.time, length: $0.length, isPlaying: $0.isPlaying) }
        web.onProblem = { [weak self] in self?.problem = $0 }
        web.onName = { [weak self] in self?.name(new.url, $0) }
        self.web = web
    }

    func pause() {
        player.pause()
        web?.pause()
    }

    @concurrent
    private static func read(_ url: URL) async -> Captions {
        guard let data = try? Data(contentsOf: url) else { return Captions() }
        return Captions(data)
    }

    private func place(at seconds: Double) {
        time = seconds
        let cue = captions.cue(at: seconds)
        let word = captions.word(at: seconds)
        let newLine = captions.index(at: seconds), newPage = slides.page(at: seconds)
        if cue != subtitle { subtitle = cue }
        if word != subtitleWord { subtitleWord = word }
        if newLine != line { line = newLine }
        if newPage != shownPage { shownPage = newPage }
    }

    func seek(to time: Double) {
        place(at: time)
        lastPage = shownPage
        if let web { return web.seek(to: time) }
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// To what was said there, or to a mark.
    func jump(to time: Double) {
        seek(to: time)
        if let page = shownPage, notes.follows { document.show(page: page) }
    }

    private func tick(_ seconds: Double, length: Double, isPlaying plays: Bool) {
        guard seconds.isFinite, video != nil else { return }
        place(at: seconds)
        if isPlaying != plays { isPlaying = plays }
        measure(seconds, of: length)
        let page = shownPage
        if page != lastPage {
            // Someone who went to another page to look something up stays
            // there, and nobody loses the page while writing on it.
            let isTogether = lastPage == nil || lastPage == document.currentPage
            if let page, notes.follows, isTogether, !document.tools.isWriting { document.show(page: page) }
            if page != nil { lastPage = page }
        }
        if isPlaying, abs(seconds - savedAt) > 15 {
            UserDefaults.standard.set(player.defaultRate, forKey: Self.speedKey)
            save()
        }
    }

    /// How long it is, and whether it was seen to its end.
    private func measure(_ seconds: Double, of length: Double) {
        guard let video, length.isFinite, length > 0 else { return }
        let old = notes.videos[video.name]
        if ((old?.length ?? 0) - length).magnitude > 1 { notes.videos[video.name, default: .init()].length = length }
        if old?.isDone != true, seconds > length * 0.95 { notes.videos[video.name, default: .init()].isDone = true }
        let isOver = !isPlaying && seconds > length - 1
        if isOver != hasEnded { hasEnded = isOver }
    }

    // MARK: Slides

    var slides: [SlideMatcher.Moment] { video.flatMap { notes.videos[$0.name]?.slides } ?? [] }

    /// Where the video is, when the pages are somewhere else.
    var otherPage: Int? { shownPage.flatMap { $0 == document.currentSlide ? nil : $0 } }

    var follows: Bool {
        get { notes.follows }
        set {
            notes.follows = newValue
            if newValue, let page = shownPage { document.show(page: page) }
            save()
        }
    }

    func start(of page: Int) -> (video: LectureVideo, time: Double)? {
        guard let start = notes.start(of: page, in: found.videos.map(\.name)) else { return nil }
        return found.videos.first { $0.name == start.video }.map { ($0, start.time) }
    }

    func go(toStartOf page: Int) async {
        guard let start = start(of: page) else { return }
        if start.video == video { seek(to: start.time) } else { await open(start.video, at: start.time) }
        lastPage = page
        document.show(page: page)
    }

    func findSlides() {
        guard let video, !video.isLink, !document.isNotebook else { return }
        search?.cancel()
        progress = 0
        let pages = document.printedCount
        search = Task { [weak self, document] in
            let slides = await SlideFinder.moments(in: video.url, of: document.file.url) { [weak self] part in
                Task { @MainActor [weak self] in self?.found(part) }
            }
            guard !Task.isCancelled, let self, self.video?.id == video.id else { return }
            progress = nil
            guard let slides else { return }
            change {
                $0.slides = slides
                $0.pageCount = pages
            }
            place(at: time)
            lastPage = shownPage
        }
    }

    private func found(_ part: Double) {
        if progress != nil { progress = part }
    }

    /// Someone knows better: from now on this page is on screen.
    func setPageHere() {
        let now = time, page = document.currentSlide
        change { video in
            var slides = video.slides ?? []
            let after = slides.first { $0.time > now }
            slides.removeAll { abs($0.time - now) < 1 }
            slides.insert(SlideMatcher.Moment(time: now, page: page), at: slides.firstIndex { $0.time > now } ?? slides.count)
            // The same page again says nothing new.
            if let after, after.page == page { slides.removeAll { $0 == after } }
            video.slides = slides
        }
        place(at: now)
        lastPage = page
    }

    // MARK: Marks and cards

    var marks: [Double] { video.flatMap { notes.videos[$0.name]?.marks } ?? [] }

    func mark(_ time: Double) {
        change { if !$0.marks.contains(where: { abs($0 - time) < 1 }) { $0.marks = ($0.marks + [time]).sorted() } }
    }

    func unmark(_ time: Double) { change { $0.marks.removeAll { $0 == time } } }

    func moment(at time: Double) -> Moment {
        Moment(page: slides.page(at: time) ?? document.currentSlide, words: captions.words(around: time))
    }

    // MARK: Keeping

    private func change(_ change: (inout VideoNotes.Video) -> Void) {
        guard let video else { return }
        // A copy, so `change` may read the notes.
        var new = notes.videos[video.name] ?? .init()
        change(&new)
        notes.videos[video.name] = new
        save()
    }

    private func keepPosition() {
        guard let video else { return }
        notes.videos[video.name, default: .init()].position = time
    }

    func save() {
        keepPosition()
        savedAt = time
        do { try document.folder.save(notes) } catch { self.error = error.localizedDescription }
    }

    /// Before the panel goes away.
    func close() {
        loading = UUID()
        isLooking = false
        stop()
        folders = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
