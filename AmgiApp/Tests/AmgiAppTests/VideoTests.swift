import AVFoundation
import Foundation
import Testing
@testable import SubjectsFeature

@MainActor
@Suite("Lecture videos")
struct VideoTests {
    private let root = URL.temporaryDirectory.appending(path: "VideoTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    private func put(_ paths: String...) throws {
        for path in paths {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
        }
    }

    private func names(_ document: String, _ subject: String, isSubject: Bool = false, picked: [String] = []) -> [String] {
        var notes = VideoNotes()
        notes.picked = picked
        return LectureVideos(for: document, in: VideoPile(of: subject, in: [.init(url: root, isSubject: isSubject)]), notes: notes).videos.map(\.name)
    }

    // MARK: Finding the video

    @Test func aLectureFindsItsVideos() throws {
        try put(
            "Reinforcement_Learning/05 - Policy Gradient - Part 2.mp4", "Reinforcement_Learning/05 - Policy Gradient - Part 1.mp4",
            "Reinforcement_Learning/05 - Policy Gradient - Part 1.srt", "Reinforcement_Learning/06 - Actor Critic.mp4",
            "02_Robotics_3/Lecture_05 - Tactile Sensors.mp4", "02_Robotics_3/_backup/Lecture_05 - Tactile Sensors old.mp4"
        )
        #expect(names("05 - Policy Gradient", "Reinforcement Learning") == ["05 - Policy Gradient - Part 1", "05 - Policy Gradient - Part 2"])
        #expect(names("05 - Policy Gradient", "RL").count == 2)
        #expect(names("Robotics-III-Chapter-05-Tactile-Sensors", "Robotics III") == ["Lecture_05 - Tactile Sensors"])
        #expect(names("Lecture 6", "Robotics III").isEmpty)
        let found = LectureVideos(for: "05 - Policy Gradient", in: VideoPile(of: "RL", in: [.init(url: root)]))
        #expect(found.videos.map { $0.captions != nil } == [true, false])
        #expect(found.others.map(\.name) == ["06 - Actor Critic", "Lecture_05 - Tactile Sensors"])
    }

    @Test func equalVideoNamesDoNotShareSubtitlesAcrossFolders() throws {
        try put(
            "Week 1/recording.mp4", "Week 1/recording.srt",
            "Week 2/recording.mp4", "Week 2/recording.vtt",
            "Week 3/recording.mp4"
        )
        let pile = VideoPile(in: [.init(url: root)])
        let found = LectureVideos(in: pile).others
        let first = try #require(found.first { $0.url.deletingLastPathComponent().lastPathComponent == "Week 1" })
        let second = try #require(found.first { $0.url.deletingLastPathComponent().lastPathComponent == "Week 2" })
        let third = try #require(found.first { $0.url.deletingLastPathComponent().lastPathComponent == "Week 3" })
        #expect(first.captions == first.url.deletingPathExtension().appendingPathExtension("srt"))
        #expect(second.captions == second.url.deletingPathExtension().appendingPathExtension("vtt"))
        #expect(third.captions == nil)
    }

    @Test func aVideoChosenDirectlyFindsItsSubtitles() throws {
        try put("Week 1/recording.mp4", "Week 1/recording.srt")
        let movie = root.appending(path: "Week 1/recording.mp4")
        let pile = VideoPile(in: [.init(url: movie)])
        let video = try #require(LectureVideos(in: pile).others.first)
        #expect(video.captions == root.appending(path: "Week 1/recording.srt"))
    }

    /// Three parts are only easy to choose from when each says what it is about.
    @Test func aPartSaysWhatItIsAbout() throws {
        let name = "08 - Neural Networks"
        try put("\(name) (Part 1 of 3 - Neurons and Architectures).mp4", "\(name) (Part 2 of 3 - Backpropagation, German).mp4", "\(name) (Teil 3 von 3).mp4")
        let pile = VideoPile(of: "Machine Learning", in: [.init(url: root, isSubject: true)])
        #expect(LectureVideos(for: name, in: pile).videos.map(\.title) == ["Part 1: Neurons and Architectures", "Part 2: Backpropagation, German", "Part 3"])
    }

    @Test func inItsOwnFolderANumberIsEnough() throws {
        try put("Week 3/recording.mp4", "Videos/lecture-5.mov")
        #expect(names("05 Policy Gradient", "RL", isSubject: true) == ["lecture-5"])
        #expect(names("Week 3 Slides", "RL", isSubject: true) == ["recording"])
        #expect(names("05 Policy Gradient", "RL").isEmpty)
        #expect(names("My Thoughts", "RL", picked: ["recording"]) == ["recording"])
    }

    // MARK: The list of a lecture

    private static let talk = "https://www.youtube.com/watch?v=dQw4w9WgXcQ"

    @Test func everyWayToWriteALinkIsTheSameVideo() throws {
        func all(_ text: String) -> [String] { VideoLink.found(in: text).map(\.link.address.absoluteString) }
        let ways = [
            "https://youtu.be/dQw4w9WgXcQ?si=abc", "youtube.com/watch?v=dQw4w9WgXcQ&list=PL1", "http://m.youtube.com/live/dQw4w9WgXcQ",
            #"<iframe width="560" src="https://www.youtube.com/embed/dQw4w9WgXcQ" title="YouTube video player"></iframe>"#,
        ]
        for way in ways { #expect(all(way) == [Self.talk]) }
        #expect(all(ways.joined(separator: "\n")) == [Self.talk])
        #expect(VideoLink.found(in: "https://youtu.be/dQw4w9WgXcQ?t=1h2m3s").first?.start == 3723)
        #expect(all("https://www.youtube.com/playlist?list=PL1 slides.pdf and/or javascript:alert(1)").isEmpty)
        #expect(try VideoSite(#require(URL(string: "https://a.example/week5/master.m3u8"))) == .film)
        #expect(try VideoSite(#require(URL(string: Self.talk))) == .youTube("dQw4w9WgXcQ"))
    }

    @Test func aLectureHasAListOfItsOwn() throws {
        try put("05 - Policy Gradient - Part 1.mp4", "05 - Policy Gradient - Part 2.mp4", "extra.mov")
        let pile = VideoPile(of: "RL", in: [.init(url: root, isSubject: true)]), first = "05 - Policy Gradient - Part 1"
        var notes = VideoNotes()
        notes.links = [VideoLink(address: try #require(URL(string: Self.talk)), name: "A Talk")]
        #expect(LectureVideos(for: "05 - Policy Gradient", in: pile, notes: notes).videos.map(\.title) == ["Part 1", "Part 2", "A Talk"])
        notes.order = [Self.talk]
        notes.removed = [first]
        notes.names = ["05 - Policy Gradient - Part 2": "After the break"]
        let found = LectureVideos(for: "05 - Policy Gradient", in: pile, notes: notes)
        #expect(found.videos.map(\.title) == ["A Talk", "After the break"])
        #expect(found.others.map(\.name) == [first, "extra"])
        #expect(try JSONDecoder().decode(VideoNotes.self, from: JSONEncoder().encode(notes)) == notes)
    }

    /// They were kept before there were links.
    @Test func olderNotesAreStillRead() throws {
        let old = Data(#"{"videos":{"A":{"position":12,"pageCount":3,"marks":[2]}},"last":"A","picked":["A"],"follows":false}"#.utf8)
        let notes = try JSONDecoder().decode(VideoNotes.self, from: old)
        #expect(notes.last == "A" && notes.picked == ["A"] && !notes.follows && notes.links.isEmpty)
        #expect(notes.videos["A"]?.start == 12 && notes.videos["A"]?.marks == [2])
    }

    @Test func aVideoComesAndGoes() async throws {
        let folder = root.appending(path: "RL")
        for part in ["Part 1", "Part 2"] { try put("RL/Policy Gradients - \(part).mp4") }
        try FileManager.default.copyItem(at: #require(TestFiles.url("Policy Gradients", "pdf")), to: folder.appending(path: "Policy Gradients.pdf"))
        let files = SubjectFiles(root: root), subject = Subject(url: folder), file = files.contents(of: subject).documents[0]
        #expect(await files.videos(of: [file], in: subject)[file.id]?.map(\.title) == ["Part 1", "Part 2"])
        let document = DocumentModel(file: file, folder: files.writing(on: file, of: subject), subject: subject.id)
        document.subjectFolder = subject.url
        #expect(await document.findVideos())
        let model = LectureVideoModel(document: document)
        await model.load()
        #expect(model.video?.title == "Part 1" && model.next?.title == "Part 2")
        await model.takeOut(model.found.videos[0])
        #expect(model.video?.title == "Part 2" && model.found.videos.count == 1 && model.next == nil)
        await model.putBack()
        #expect(model.found.videos.map(\.title) == ["Part 1", "Part 2"])
        model.move(from: [0], to: 2)
        model.rename(model.found.videos[0], to: "  The proof ")
        #expect(model.found.videos.map(\.title) == ["The proof", "Part 1"])
        #expect(model.video?.title == "The proof")
        model.close()
        // All of it is there the next time.
        let again = LectureVideoModel(document: document)
        await again.load()
        #expect(again.found.videos.map(\.title) == ["The proof", "Part 1"] && again.video?.title == "The proof")
        again.close()
    }

    @Test func anOpenVideoRefreshesItsSubtitlesWithoutReplacingThePlayerItem() async throws {
        let folder = root.appending(path: "RL")
        try put("RL/Policy Gradients.mp4")
        let fixture = try #require(TestFiles.url("Policy Gradients", "pdf"))
        try FileManager.default.copyItem(at: fixture, to: folder.appending(path: "Policy Gradients.pdf"))
        let files = SubjectFiles(root: root), subject = Subject(url: folder)
        let file = try #require(files.contents(of: subject).documents.first)
        let document = DocumentModel(file: file, folder: files.writing(on: file, of: subject), subject: subject.id)
        document.subjectFolder = subject.url
        let model = LectureVideoModel(document: document)
        defer { model.close() }

        await model.load()
        let item = try #require(model.player.currentItem)
        #expect(!model.captions.hasCues)
        let subtitleFile = folder.appending(path: "Policy Gradients.srt")
        try Data("1\n00:00:00,000 --> 00:01:00,000\nNew subtitles.\n".utf8).write(to: subtitleFile)

        await model.load()
        #expect(model.player.currentItem === item)
        #expect(model.subtitle == "New subtitles.")
        try FileManager.default.removeItem(at: subtitleFile)
        await model.load()
        #expect(model.player.currentItem === item)
        #expect(model.subtitle == nil)
    }

    // MARK: What was said

    @Test func subtitlesBecomeSentences() {
        let captions = Captions("1\r\n00:00:01,000 --> 00:00:02,000\r\nHere comes\r\n\r\n2\r\n00:00:02,000 --> 00:00:03,500\r\nthe <i>log trick</i>.\r\n\r\n3\r\n00:01:00,000 --> 00:01:02,000\r\nNext slide.\r\n")
        #expect(captions.lines.map(\.text) == ["Here comes the log trick.", "Next slide."])
        #expect(captions.lines.map(\.start) == [1, 60])
        #expect(captions.index(at: 0.5) == nil)
        #expect(captions.index(at: 30) == 0)
        #expect(captions.found("TRICK log").map(\.id) == [0])
        #expect(captions.words(around: 2) == "Here comes the log trick.")
    }

    @Test func playbackSubtitlesKeepTheirOwnTiming() {
        let captions = Captions("""
        WEBVTT

        00:01.000 --> 00:04.000
        Here comes

        00:02.000 --> 00:03.000 align:center
        the log trick.

        00:06.000 --> 00:07.000
        Next slide.
        """)
        #expect(captions.hasCues)
        #expect(captions.cue(at: 0.9) == nil)
        #expect(captions.cue(at: 1) == "Here comes")
        #expect(captions.cue(at: 2) == "the log trick.")
        #expect(captions.cue(at: 3) == "Here comes")
        #expect(captions.cue(at: 4) == nil)
        #expect(captions.index(at: 4) == 0)
        #expect(captions.cue(at: 6) == "Next slide.")
        #expect(captions.cue(at: 7) == nil)
    }

    @Test func playbackSubtitlesHighlightOneWordAtATime() {
        let captions = Captions("""
        WEBVTT

        00:00.000 --> 00:04.000
        Here comes the log trick
        """)
        #expect(captions.word(at: 0.5)?.word == "Here")
        #expect(captions.word(at: 1.2)?.word == "comes")
        #expect(captions.word(at: 2.2)?.word == "the")
        #expect(captions.word(at: 3.5)?.word == "trick")
        #expect(captions.word(at: 4)?.word == nil)
    }

    @Test func playbackSubtitlesUseInlineWordTimingsWhenAvailable() {
        let captions = Captions("""
        WEBVTT

        00:00.000 --> 00:04.000
        <00:00:00.500>Here <00:00:01.250>comes <00:00:02.500>the <00:00:03.250>log trick
        """)
        #expect(captions.cue(at: 0.6) == "Here comes the log trick")
        #expect(captions.word(at: 0.6)?.word == "Here")
        #expect(captions.word(at: 1.3)?.word == "comes")
        #expect(captions.word(at: 2.6)?.word == "the")
        #expect(captions.word(at: 3.3)?.word == "log")
        #expect(captions.word(at: 3.8)?.word == "trick")
    }

    @Test func aUTF16SubtitleFileSkipsAnInvalidCue() throws {
        let file = """
        1
        00:00:NaN --> 00:00:03,000
        Invalid cue.

        2
        00:00:01,000 --> 00:00:02,000
        Café.
        """
        let captions = Captions(try #require(file.data(using: .utf16)))
        #expect(captions.lines.map(\.text) == ["Café."])
        #expect(captions.cue(at: 1) == "Café.")
    }

    // MARK: Pages in the video

    /// The recording is made by `make_video.sh`: page 1 from the start, page 2
    /// after 8 seconds, a dark room after 18, page 3 after 24, page 4 after 34.
    /// Such a short break in between is not worth a mark.
    @Test func thePagesAreFoundInARecording() async throws {
        let video = try #require(TestFiles.url("Policy Gradients", "mp4")), document = try #require(TestFiles.url("Policy Gradients", "pdf"))
        let moments = try #require(await SlideFinder.moments(in: video, of: document) { _ in })
        #expect(moments.map(\.page) == [0, 1, 2, 3])
        for (moment, time) in zip(moments, [0.0, 8, 24, 34]) { #expect((moment.time - time).magnitude <= 5) }
    }

    /// A camera or a film for a while is no page.
    @Test func aLongBreakIsNoPage() throws {
        func picture(_ seed: Int) throws -> SlideMatcher.Picture {
            // White paper with dark blocks in the middle, others on every page.
            try #require(SlideMatcher.Picture((0..<SlideMatcher.Picture.height).flatMap { y in
                (0..<SlideMatcher.Picture.width).map { x in
                    let column = x / 16, row = y / 15
                    let isInside = (1...8).contains(column) && (1...4).contains(row)
                    return isInside && (column * row * seed + column * 3 + row) % 5 < 2 ? UInt8(60) : 235
                }
            }))
        }
        let pages = try (1...3).map(picture)
        let dark = try #require(SlideMatcher.Picture([UInt8](repeating: 20, count: SlideMatcher.Picture.width * SlideMatcher.Picture.height)))
        let shown = [pages[0], pages[0], pages[1], pages[1], dark, dark, dark, dark, pages[2], pages[2]]
        let frames = shown.enumerated().map { (time: Double($0.offset * 5), picture: $0.element) }
        let moments = SlideMatcher(pages: pages).moments(frames)
        #expect(moments == [.init(time: 0, page: 0), .init(time: 10, page: 1), .init(time: 20, page: nil), .init(time: 40, page: 2)])
    }

    @Test func theSlidesFollowUntilSomeoneLeaves() async throws {
        let folder = root.appending(path: "RL/Lectures")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for type in ["mp4", "srt", "pdf"] {
            try FileManager.default.copyItem(at: #require(TestFiles.url("Policy Gradients", type)), to: folder.appending(path: "Policy Gradients.\(type)"))
        }
        let files = SubjectFiles(root: root), subject = Subject(url: root.appending(path: "RL")), file = files.contents(of: subject).documents[0]
        let document = DocumentModel(file: file, folder: files.writing(on: file, of: subject), subject: subject.id)
        document.subjectFolder = subject.url
        var notes = VideoNotes()
        notes.videos["Policy Gradients"] = .init(slides: [.init(time: 0, page: 0), .init(time: 8, page: 1), .init(time: 24, page: 2)], pageCount: document.pageCount)
        try document.folder.save(notes)

        let model = LectureVideoModel(document: document)
        await model.load()
        #expect(model.video?.name == "Policy Gradients")
        #expect(model.captions.lines.count == 7)
        model.seek(to: 0.5)
        #expect(model.subtitle == "Welcome back. Today we talk")
        model.seek(to: 8)
        #expect(model.subtitle == nil)
        #expect(model.line == 0)
        #expect(model.start(of: 1)?.time == 8)
        model.jump(to: 9)
        #expect(document.target?.page == 1)
        #expect(model.moment(at: 9).page == 1)
        model.mark(25)
        model.mark(25.4)
        #expect(model.marks == [25])
        // It was another page after all.
        document.pageBecameCurrent(3)
        model.seek(to: 24)
        model.setPageHere()
        #expect(model.slides.page(at: 30) == 3)
        model.close()
        let kept = document.folder.loadVideo()
        #expect(kept.last == "Policy Gradients")
        #expect(kept.videos["Policy Gradients"]?.marks == [25])
        #expect(kept.videos["Policy Gradients"]?.position == 24)
    }
}

/// Files that lie beside the tests.
enum TestFiles {
    private final class Here {}

    static func url(_ name: String, _ type: String) -> URL? { Bundle(for: Here.self).url(forResource: name, withExtension: type) }
}
