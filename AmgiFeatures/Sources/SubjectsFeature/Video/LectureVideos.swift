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
    /// "Part 2", or its whole name.
    var title: String

    var id: String { url.path }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

/// Finds the videos of a document by their names. They stay where they are:
/// a term of lectures is many gigabytes.
struct LectureVideos: Sendable {
    static let types: Set<String> = ["mp4", "m4v", "mov"]
    private static let captionTypes = ["srt", "vtt"]

    /// A folder to look in, or one video.
    struct Place: Equatable, Sendable {
        let url: URL
        /// The folder of the subject itself. Others can hold videos of all
        /// courses.
        var isSubject = false
    }

    private struct Found {
        let video: LectureVideo
        let isOfSubject: Bool
        let number: LectureNumber?
        let words: [String]
    }

    /// Of this document, in order.
    private(set) var videos: [LectureVideo] = []
    /// What else is there. Those of the same subject come first.
    private(set) var others: [LectureVideo] = []

    var isEmpty: Bool { videos.isEmpty && others.isEmpty }

    /// - Parameter picked: the names of videos that someone chose by hand.
    init(for document: String, of subject: String, in places: [Place], picked: [String] = []) {
        let all = Self.found(in: places, subject: subject)
        let number = LectureNumber(name: document), words = Self.words(document)
        let topic = Set(Self.topic(words))
        func has(_ one: Found, name: Bool = false, number isNumber: Bool = false, topic isTopic: Bool = false) -> Bool {
            if name, words.isEmpty || !one.words.starts(with: words) { return false }
            if isNumber, one.number == nil || one.number != number { return false }
            return !isTopic || !topic.isDisjoint(with: Self.topic(one.words))
        }
        let mine = all.filter(\.isOfSubject)
        let ways = [
            all.filter { picked.contains($0.video.name) }, mine.filter { has($0, name: true) }, mine.filter { has($0, number: true, topic: true) },
            mine.filter { has($0, number: true) }, all.filter { has($0, name: true, topic: true) }, all.filter { has($0, number: true, topic: true) },
        ]
        let chosen = Set((ways.first { !$0.isEmpty } ?? []).map(\.video.id))
        var names: Set<String> = []
        videos = Self.sorted(all.map(\.video).filter { chosen.contains($0.id) && names.insert($0.name).inserted })
        let rest = all.filter { !chosen.contains($0.video.id) }
        others = Self.sorted(rest.filter(\.isOfSubject).map(\.video)) + Self.sorted(rest.filter { !$0.isOfSubject }.map(\.video))
    }

    private static func sorted(_ videos: [LectureVideo]) -> [LectureVideo] {
        videos.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Files

    private static func found(in places: [Place], subject: String) -> [Found] {
        var captions: [String: URL] = [:], all: [Found] = [], seen: Set<String> = []
        for place in places {
            let depth = place.url.pathComponents.count - 1
            for url in files(in: place.url) where seen.insert(url.path).inserted {
                let type = url.pathExtension.lowercased(), name = url.deletingPathExtension().lastPathComponent
                if captionTypes.contains(type) {
                    captions[name] = captions[name] ?? url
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
        return all.map { one in
            let video = LectureVideo(url: one.video.url, captions: captions[one.video.name], title: one.video.title)
            return Found(video: video, isOfSubject: one.isOfSubject, number: one.number, words: one.words)
        }
    }

    private static func files(in place: URL) -> [URL] {
        if types.contains(place.pathExtension.lowercased()) { return [place] }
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

    /// "Part 2", when the name says so.
    private static func title(of name: String) -> String {
        guard let part = name.firstMatch(of: /(?i)\b(part|teil)\s*(\d{1,2})\b/) else { return name }
        return L("Part \(String(part.2))")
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
    }

    static let file = "video.json"

    /// By the name of the file.
    var videos: [String: Video] = [:]
    /// The one that was on screen last.
    var last: String?
    /// Chosen by hand, because their names say nothing.
    var picked: [String] = []
    /// The slides turn with the video.
    var follows = true

    /// Where a page comes for the first time, first in the video on screen.
    func start(of page: Int, in names: [String]) -> (video: String, time: Double)? {
        for name in ([last].compactMap { $0 } + names) where names.contains(name) {
            if let time = videos[name]?.slides?.start(of: page) { return (name, time) }
        }
        return nil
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
