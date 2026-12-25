import CoreGraphics
import Testing
@testable import SubjectsFeature

/// The topics of a lecture from the titles of its slides.
@Suite("Topics of a lecture")
struct LectureOutlineTests {
    typealias Entry = LectureOutline.Entry
    typealias Line = LectureOutline.Line
    typealias Topic = LectureOutline.Topic

    private func line(_ text: String, x: CGFloat = 50, y: CGFloat, height: CGFloat) -> Line {
        Line(text: text, rect: CGRect(x: x, y: y, width: CGFloat(text.count) * height * 0.5, height: height))
    }

    private let size = CGSize(width: 1000, height: 562)

    @Test func theLargestWordsAboveAreTheTitle() {
        let lines = [
            line("KIT – Robotics", y: 8, height: 12), line("Policy gradient theorem", y: 40, height: 40),
            line("Good trajectories become more likely", y: 200, height: 26), line("HUGE", y: 400, height: 90),
        ]
        #expect(LectureOutline.title(of: lines, in: size) == "Policy gradient theorem")
        #expect(LectureOutline.title(of: [line("all below", y: 300, height: 30)], in: size) == nil)
        #expect(LectureOutline.title(of: [], in: size) == nil)
    }

    @Test func aTitleCanHaveTwoLines() {
        let lines = [line("Gaze Stabilization based on", y: 30, height: 40), line("the Reafference Principle", y: 76, height: 40)]
        #expect(LectureOutline.title(of: lines, in: size) == "Gaze Stabilization based on the Reafference Principle")
    }

    @Test func aFormulaIsNoTitle() {
        let lines = [line("sz 1 = K 1 [a 1 b 1 t 1 ] @ y A", y: 60, height: 60), line("Homography", y: 20, height: 30)]
        #expect(LectureOutline.title(of: lines, in: size) == "Homography")
    }

    @Test func slidesWithTheSameTitleAreOneTopic() {
        let outline = LectureOutline(titles: ["Lecture 5", "Fix 1", nil, "Bellman (1)", "Bellman (2)", "Bellman (III)", "Agenda", "Bellman", "Summary"])
        #expect(outline.topics == [
            Topic(title: "Fix 1", pages: [1, 2]), Topic(title: "Bellman (1)", pages: [3, 4, 5]), Topic(title: "Bellman", pages: [7]),
            Topic(title: "Summary", pages: [8]),
        ])
        #expect(outline.count == 4)
    }

    @Test func namesInThePDFAreBetter() {
        let contents = [Entry(title: "Folie 1: Start", page: 0, level: 0), Entry(title: "Folie 2: Baselines", page: 1, level: 0),
                        Entry(title: "Folie 3: Baselines", page: 2, level: 0), Entry(title: "Slide 4", page: 3, level: 0),
                        Entry(title: "Slide 5: Advantage", page: 4, level: 0)]
        let outline = LectureOutline(titles: [nil, "garbage 77", nil, "Value", nil], contents: contents)
        #expect(outline.topics == [
            Topic(title: "Baselines", pages: [1, 2]), Topic(title: "Value", pages: [3]), Topic(title: "Advantage", pages: [4]),
        ])
    }

    @Test func sectionsHoldTheirSlides() {
        let titles: [String?] = ["Start", "Goal", "Vision", "Gaze", "Reflex", "Reflex", "Search", "Pushing"]
        let contents = [Entry(title: "Default section", page: 0, level: 0), Entry(title: "Gaze", page: 3, level: 0), Entry(title: "Search:", page: 6, level: 0)]
        let outline = LectureOutline(titles: titles, contents: contents)
        #expect(outline.topics == [
            Topic(title: "Goal", pages: [1]), Topic(title: "Vision", pages: [2]),
            Topic(title: "Gaze", pages: [3], below: [Topic(title: "Reflex", pages: [4, 5])]),
            Topic(title: "Search", pages: [6], below: [Topic(title: "Pushing", pages: [7])]),
        ])
    }

    @Test func aScriptHasChapters() {
        let outline = LectureOutline(chapters: [
            Entry(title: "1 Bandits", page: 3, level: 0), Entry(title: "1.1 Regret", page: 5, level: 1), Entry(title: "1.1.1 Proof", page: 6, level: 2),
            Entry(title: "2 MDPs", page: 20, level: 0),
        ])
        #expect(outline.topics == [
            Topic(title: "1 Bandits", pages: [3], below: [Topic(title: "1.1 Regret", pages: [5])]), Topic(title: "2 MDPs", pages: [20]),
        ])
        #expect(LectureOutline(chapters: []).topics.isEmpty)
    }
}
