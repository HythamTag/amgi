//
//  LectureVideoModel.swift
//  SubjectsFeature
//

import AppShared
import AVFoundation
import Foundation
import Handwriting
import Observation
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
    private(set) var found = LectureVideos(for: "", of: "", in: [])
    private(set) var video: LectureVideo?
    private(set) var captions = Captions(lines: [])
    /// What is said now.
    private(set) var line: Int?
    /// The page on screen in the video.
    private(set) var shownPage: Int?
    private(set) var isPlaying = false
    /// How far the search for the slides is. `nil` when nobody searches.
    private(set) var progress: Double?
    private(set) var notes: VideoNotes
    var error: String?

    /// Seconds from the start. The views only see when a line or a page
    /// changes, not every half second.
    @ObservationIgnored private(set) var time = 0.0
    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored private var folders: OpenVideoFolders?
    @ObservationIgnored private var watch: Any?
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
        isLooking = true
        defer { isLooking = false }
        let folders = VideoFolders().open()
        self.folders = folders
        var places = folders.urls.map { LectureVideos.Place(url: $0) }
        if let own = document.subjectFolder { places.insert(LectureVideos.Place(url: own, isSubject: true), at: 0) }
        found = await Self.find(document.file.name, document.subject, places, notes.picked)
        if let video, found.videos.contains(video) { return }
        if let start = document.startsVideo {
            document.startsVideo = nil
            if let wanted = found.videos.first(where: { $0.name == start.name }) {
                await open(wanted, at: start.time)
                if let page = shownPage { document.show(page: page) }
                return
            }
        }
        if let next = found.videos.first(where: { $0.name == notes.last }) ?? found.videos.first { await open(next) }
    }

    /// A folder can hold thousands of files.
    @concurrent
    private static func find(_ document: String, _ subject: String, _ places: [LectureVideos.Place], _ picked: [String]) async -> LectureVideos {
        LectureVideos(for: document, of: subject, in: places, picked: picked)
    }

    /// The name of a video that was here before and is gone now.
    var missing: String? { video == nil && !isLooking ? notes.last : nil }

    func add(_ urls: [URL]) async {
        do {
            for url in urls {
                try VideoFolders().add(url)
                // Someone who points at one video means this lecture.
                if LectureVideos.types.contains(url.pathExtension.lowercased()) { pick(url.deletingPathExtension().lastPathComponent) }
            }
        } catch {
            self.error = error.localizedDescription
        }
        await load()
    }

    func choose(_ video: LectureVideo) async {
        pick(video.name)
        await load()
    }

    private func pick(_ name: String) {
        // Those that were found by themselves stay with it.
        notes.picked = (notes.picked.isEmpty ? found.videos.map(\.name) : notes.picked).filter { $0 != name } + [name]
        notes.last = name
        save()
        video = nil
    }

    // MARK: Playing

    func open(_ new: LectureVideo, at start: Double? = nil) async {
        keepPosition()
        search?.cancel()
        progress = nil
        video = new
        lastPage = nil
        notes.last = new.name
        captions = if let file = new.captions { await Self.read(file) } else { Captions(lines: []) }
        guard video == new else { return }
        player.replaceCurrentItem(with: AVPlayerItem(url: new.url))
        seek(to: start ?? notes.videos[new.name]?.position ?? 0)
        if watch == nil {
            watch = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
                MainActor.assumeIsolated { self?.tick(time.seconds) }
            }
        }
        // A video is heard also when the iPad is set to silent.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        if notes.videos[new.name]?.slides == nil || notes.videos[new.name]?.pageCount != document.printedCount { findSlides() }
    }

    @concurrent
    private static func read(_ url: URL) async -> Captions {
        guard let data = try? Data(contentsOf: url) else { return Captions(lines: []) }
        return Captions(String(decoding: data, as: UTF8.self))
    }

    private func place(at seconds: Double) {
        time = seconds
        let newLine = captions.index(at: seconds), newPage = slides.page(at: seconds)
        if newLine != line { line = newLine }
        if newPage != shownPage { shownPage = newPage }
    }

    func seek(to time: Double) {
        place(at: time)
        lastPage = shownPage
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// To what was said there, or to a mark.
    func jump(to time: Double) {
        seek(to: time)
        if let page = shownPage, notes.follows { document.show(page: page) }
    }

    private func tick(_ seconds: Double) {
        guard seconds.isFinite, video != nil else { return }
        place(at: seconds)
        if isPlaying != (player.rate > 0) { isPlaying.toggle() }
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
        guard let video, !document.isNotebook else { return }
        search?.cancel()
        progress = 0
        let pages = document.printedCount
        search = Task { [weak self, document] in
            let slides = await SlideFinder.moments(in: video.url, of: document.file.url) { [weak self] part in
                Task { @MainActor [weak self] in self?.found(part) }
            }
            guard !Task.isCancelled, let self, self.video == video else { return }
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
        change(&notes.videos[video.name, default: .init()])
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
        player.pause()
        search?.cancel()
        if video != nil { save() }
        if let watch { player.removeTimeObserver(watch) }
        watch = nil
        player.replaceCurrentItem(with: nil)
        folders = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
