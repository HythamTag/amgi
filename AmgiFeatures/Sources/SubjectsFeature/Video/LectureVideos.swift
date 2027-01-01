//
//  LectureVideos.swift
//  SubjectsFeature
//

import Foundation
import Theme

/// A recording of a lecture, or a part of it.
struct LectureVideo: Identifiable, Equatable, Sendable {
    let url: URL
    let captions: URL?
    /// "Part 2", its whole name, or what someone called it.
    var title: String
    /// On the internet, and not on the iPad.
    var isLink = false

    var id: String { isLink ? url.absoluteString : url.path }
    /// What is remembered about it lies below this name.
    var name: String { isLink ? url.absoluteString : url.deletingPathExtension().lastPathComponent }
    var site: VideoSite { isLink ? VideoSite(url) : .film }
}

/// All videos in some folders. They stay where they are: a term of lectures is
/// many gigabytes. One look at the folders is enough for all documents.
struct VideoPile: Sendable {
    /// A folder to look in, or one video.
    struct Place: Equatable, Sendable {
        let url: URL
        /// The folder of the subject itself. Others can hold videos of all
        /// courses.
        var isSubject = false
    }

    fileprivate struct Found {
        let video: LectureVideo
        let isOfSubject: Bool
        let number: LectureNumber?
        let words: [String]
    }

    fileprivate let all: [Found]

    init(of subject: String = "", in places: [Place] = []) { all = LectureVideos.found(in: places, subject: subject) }

    var isEmpty: Bool { all.isEmpty }
}

/// The videos of one document. They are found by their names, and by what
/// someone chose, added or took out.
struct LectureVideos: Sendable {
    typealias Place = VideoPile.Place
    fileprivate typealias Found = VideoPile.Found

    static let types: Set<String> = ["mp4", "m4v", "mov"]
    static let captionTypes = ["srt", "vtt"]

    /// Of this document, in order.
    private(set) var videos: [LectureVideo] = []
    /// What else is there. Those of the same subject come first.
    private(set) var others: [LectureVideo] = []

    init(for document: String = "", in pile: VideoPile = VideoPile(), notes: VideoNotes = VideoNotes()) {
        let all = pile.all
        let number = LectureNumber(name: document), words = Self.words(document)
        let topic = Set(Self.topic(words))
        func has(_ one: Found, name: Bool = false, number isNumber: Bool = false, topic isTopic: Bool = false) -> Bool {
            if name, words.isEmpty || !one.words.starts(with: words) { return false }
            if isNumber, one.number == nil || one.number != number { return false }
            return !isTopic || !topic.isDisjoint(with: Self.topic(one.words))
        }
        let mine = all.filter(\.isOfSubject)
        let ways = [
            all.filter { notes.picked.contains($0.video.name) }, mine.filter { has($0, name: true) }, mine.filter { has($0, number: true, topic: true) },
            mine.filter { has($0, number: true) }, all.filter { has($0, name: true, topic: true) }, all.filter { has($0, number: true, topic: true) },
        ]
        let chosen = Set((ways.first { !$0.isEmpty } ?? []).filter { !notes.removed.contains($0.video.name) }.map(\.video.id))
        var names: Set<String> = []
        let files = Self.sorted(all.map(\.video).filter { chosen.contains($0.id) && names.insert($0.name).inserted })
        let links = notes.links.map { LectureVideo(url: $0.address, captions: nil, title: $0.shortName, isLink: true) }
        videos = Self.arranged(files + links, by: notes.order).map { video in
            var video = video
            if let name = notes.names[video.name] { video.title = name }
            return video
        }
        let rest = all.filter { !chosen.contains($0.video.id) }
        others = Self.sorted(rest.filter(\.isOfSubject).map(\.video)) + Self.sorted(rest.filter { !$0.isOfSubject }.map(\.video))
    }

    /// What nobody has moved yet comes after the rest.
    private static func arranged(_ videos: [LectureVideo], by order: [String]) -> [LectureVideo] {
        order.compactMap { name in videos.first { $0.name == name } } + videos.filter { !order.contains($0.name) }
    }

    private static func sorted(_ videos: [LectureVideo]) -> [LectureVideo] {
        videos.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Files

    fileprivate static func found(in places: [Place], subject: String) -> [Found] {
        var captions: [String: URL] = [:], all: [Found] = [], seen: Set<String> = []
        for place in places {
            let depth = place.url.pathComponents.count - 1
            for url in files(in: place.url) where seen.insert(url.path).inserted {
                let type = url.pathExtension.lowercased(), name = url.deletingPathExtension().lastPathComponent
                if captionTypes.contains(type) {
                    let stem = url.deletingPathExtension().standardizedFileURL.path
                    if captions[stem] == nil || type == "srt" { captions[stem] = url }
                } else if types.contains(type) {
                    let folders = url.deletingLastPathComponent().pathComponents.dropFirst(depth)
                    all.append(Found(
                        video: LectureVideo(url: url, captions: nil, title: title(of: name)),
                        isOfSubject: place.isSubject || (folders + [name]).contains { isAbout(subject, $0) },
                        // "Lecture 5/recording.mp4"
                        number: LectureNumber(name: name) ?? folders.last.flatMap { LectureNumber(name: $0) }, words: words(name)
                    ))
                }
            }
        }
        // A shared subtitle folder can still supply an unambiguous match.
        let byName = Dictionary(grouping: captions.values) { $0.deletingPathExtension().lastPathComponent }
        let videosByName = Dictionary(grouping: all) { $0.video.name }
        return all.map { one in
            let url = one.video.url, name = one.video.name
            let nearby = captions[url.deletingPathExtension().standardizedFileURL.path]
            let elsewhere = videosByName[name]?.count == 1 && byName[name]?.count == 1 ? byName[name]?.first : nil
            let video = LectureVideo(url: url, captions: nearby ?? elsewhere, title: one.video.title)
            return Found(video: video, isOfSubject: one.isOfSubject, number: one.number, words: one.words)
        }
    }

    private static func files(in place: URL) -> [URL] {
        let type = place.pathExtension.lowercased()
        if captionTypes.contains(type) { return [place] }
        if types.contains(type) {
            let stem = place.deletingPathExtension()
            let siblings = captionTypes.map { stem.appendingPathExtension($0) }
            return [place] + siblings.filter { FileManager.default.isReadableFile(atPath: $0.path) }
        }
        guard let walker = FileManager.default.enumerator(at: place, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var files: [URL] = []
        while let url = walker.nextObject() as? URL {
            // "_backup" and "_raw" are nothing to look at.
            if url.lastPathComponent.hasPrefix("_") || url.lastPathComponent == SubjectFiles.writingFolder {
                walker.skipDescendants()
            } else {
                files.append(url)
            }
        }
        return files
    }

    // MARK: Names

    private static func words(_ name: String) -> [String] {
        name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static let emptyWords: Set<String> = [
        "lecture", "lectures", "chapter", "part", "video", "videos", "recording", "vorlesung", "kapitel", "teil", "the", "and", "for", "with",
        "introduction", "slides",
    ]
    private static let roman = ["ii": "2", "iii": "3", "iv": "4"]

    /// What the lecture is about: no numbers and no words that all have.
    private static func topic(_ words: [String]) -> [String] { words.filter { $0.count > 2 && !emptyWords.contains($0) && Int($0) == nil } }

    static func topicWords(_ name: String) -> [String] { topic(words(name)) }

    /// "03_Reinforcement_Learning" and "RL" are Reinforcement Learning, and
    /// "Robotics 3" is Robotics III.
    private static func isAbout(_ subject: String, _ name: String) -> Bool {
        func plain(_ name: String) -> [String] {
            let words = words(name).map { roman[$0] ?? $0 }
            return words.first.map { $0.hasPrefix("0") && words.count > 1 } == true ? Array(words.dropFirst()) : words
        }
        func isShort(_ short: [String], for long: [String]) -> Bool {
            long.count > 1 && short.contains(String(long.compactMap(\.first)))
        }
        let subject = plain(subject), name = plain(name)
        guard !subject.isEmpty, !name.isEmpty else { return false }
        return Set(name).isSuperset(of: subject) || isShort(name, for: subject) || isShort(subject, for: name)
    }

    /// "Part 2: Backpropagation" of "08 - Neural Networks (Part 2 of 3 -
    /// Backpropagation)", or else the name without its lines.
    private static func title(of name: String) -> String {
        let name = name.replacingOccurrences(of: "_", with: " ")
        guard let part = name.firstMatch(of: /(?i)\b(?:part|teil)\s*(\d{1,2})\b(?:\s*(?:of|von|\/)\s*\d{1,2}\b)?/) else { return name }
        // Behind a line, or in the same brackets.
        let rest = name[part.range.upperBound...].drop { !$0.isLetter && !$0.isNumber }
        let about = rest.prefix { $0 != ")" }.trimmingCharacters(in: .whitespaces)
        let number = L("Part \(String(part.1))")
        return about.isEmpty ? number : "\(number): \(about)"
    }
}

/// What someone did with the videos of a document. It lies beside the ink.
struct VideoNotes: Codable, Equatable, Sendable {
    struct Video: Codable, Equatable, Sendable {
        /// Where it goes on.
        var position = 0.0
        /// Which slide comes when. `nil` until it was looked for.
        var slides: [SlideMatcher.Moment]?
        /// The document had so many pages then.
        var pageCount = 0
        /// Moments to come back to.
        var marks: [Double] = []
        /// In seconds. `nil` until it was played.
        var length: Double?
        /// It was watched to its end once.
        var isDone: Bool?

        /// Where it goes on. After the end that is the start.
        var start: Double { length.map { position > $0 - 10 } == true ? 0 : position }

        /// "12:04 of 45:10"
        var watched: String {
            let length = length.map { ExamClock.text($0) }
            if start > 5 {
                let time = ExamClock.text(start)
                return length.map { L("\(time) of \($0)") } ?? L("Stopped at \(time)")
            }
            return isDone == true ? L("Watched") : length ?? L("Not watched yet")
        }
    }

    static let file = "video.json"

    /// By the name of the file, or the address of a link.
    var videos: [String: Video] = [:]
    /// The one that was on screen last.
    var last: String?
    /// Chosen by hand, because their names say nothing.
    var picked: [String] = []
    /// The slides turn with the video.
    var follows = true
    /// On the internet.
    var links: [VideoLink] = []
    /// What someone called them.
    var names: [String: String] = [:]
    /// As someone sorted them.
    var order: [String] = []
    /// Not of this lecture, whatever their names say.
    var removed: [String] = []

    /// Where a page comes for the first time, first in the video on screen.
    func start(of page: Int, in names: [String]) -> (video: String, time: Double)? {
        for name in ([last].compactMap { $0 } + names) where names.contains(name) {
            if let time = videos[name]?.slides?.start(of: page) { return (name, time) }
        }
        return nil
    }
}

extension VideoNotes {
    /// Older notes know less.
    init(from decoder: any Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: CodingKeys.self)
        videos = try box.decodeIfPresent([String: Video].self, forKey: .videos) ?? [:]
        last = try box.decodeIfPresent(String.self, forKey: .last)
        picked = try box.decodeIfPresent([String].self, forKey: .picked) ?? []
        follows = try box.decodeIfPresent(Bool.self, forKey: .follows) ?? true
        links = try box.decodeIfPresent([VideoLink].self, forKey: .links) ?? []
        names = try box.decodeIfPresent([String: String].self, forKey: .names) ?? [:]
        order = try box.decodeIfPresent([String].self, forKey: .order) ?? []
        removed = try box.decodeIfPresent([String].self, forKey: .removed) ?? []
    }
}

extension WritingFolder {
    func loadVideo() -> VideoNotes {
        guard let data = try? Data(contentsOf: url.appending(path: VideoNotes.file)) else { return VideoNotes() }
        return (try? JSONDecoder().decode(VideoNotes.self, from: data)) ?? VideoNotes()
    }

    func save(_ notes: VideoNotes) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try JSONEncoder().encode(notes).write(to: url.appending(path: VideoNotes.file), options: .atomic)
    }
}
