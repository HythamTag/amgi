import AnkiKit
import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import AppShared
@testable import ReviewCore
@testable import ReviewFeature

@Suite("Hints")
struct AnswerStepsTests {
    private func steps(_ answer: String) -> [String] { AnswerSteps.steps(ofBack: "Q<hr id=answer>" + answer) }
    private func words(_ answer: String) -> [String] { steps(answer).map(AnswerSteps.words) }

    @Test func paragraphsLinesAndPointsAreSteps() {
        #expect(words("<p>a</p><p>b</p>") == ["a", "b"])
        #expect(words("a<br>b<br><br>c") == ["a", "b", "c"])
        #expect(steps("<ol><li>x</li><li>y</li></ol>") == ["<ol start=\"1\"><li>x</li></ol>", "<ol start=\"2\"><li>y</li></ol>"])
    }

    @Test func theLookAroundTheAnswerStays() {
        #expect(steps("<div class=\"content\"><p>a</p><p>b</p></div>") == [
            "<div class=\"content\"><p>a</p></div>", "<div class=\"content\"><p>b</p></div>",
        ])
    }

    @Test func aFormulaIsNeverCut() {
        #expect(words(#"\[ a <br> b \]<br>next"#) == [#"\[ a b \]"#, "next"])
    }

    @Test func whatOnlyAnnouncesGoesWithTheNext() {
        #expect(words("Two parts:<ul><li>x</li><li>y</li></ul>") == ["Two parts: x", "y"])
        #expect(words("<h3>Title</h3><p>a</p><p>b</p>") == ["Title a", "b"])
    }

    @Test func aCardWithoutALineHasNoHints() {
        #expect(AnswerSteps.steps(ofBack: "<p>a</p><p>b</p>").isEmpty)
    }
}

@Suite("Missed cards")
struct MissedCardTests {
    @Test func theFirstWordComesBeforeThePause() {
        let told = (0...20).filter { MissedCard.isWorthALook(misses: $0, limit: 8) }
        #expect(told == [4, 8, 12, 16, 20])
        #expect((0...6).filter { MissedCard.isWorthALook(misses: $0, limit: 3) } == [2, 3, 5])
        #expect(!(0...20).contains { MissedCard.isWorthALook(misses: $0, limit: 0) })
    }
}

@Suite("Memory of a card")
struct MemoryCurveTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func answer(_ daysAgo: Double, stability: Double?, rating: Rating? = .good, interval: TimeInterval = 86_400) -> CardInfo.Review {
        CardInfo.Review(
            date: now.addingTimeInterval(-daysAgo * 86_400), kind: .review, rating: rating, interval: interval, taken: 5,
            memory: stability.map { CardInfo.Memory(stabilityDays: $0, difficulty: 5) }
        )
    }

    private func info(_ history: [CardInfo.Review], chance: Double? = nil, interval: Int = 3) -> CardInfo {
        CardInfo(deck: "RL", added: now, intervalDays: interval, retrievability: chance, goal: 0.9, decay: 0.1542, history: history)
    }

    @Test func theChanceIsNinetyPercentAfterTheStability() {
        #expect((MemoryCurve.chance(after: 7, 7, decay: nil) - 0.9).magnitude < 1e-9)
        #expect((MemoryCurve.chance(after: 7, 7, decay: 0.1542) - 0.9).magnitude < 1e-9)
        #expect(MemoryCurve.chance(after: 0, 7, decay: 0.1542) == 1)
    }

    @Test func everyAnswerStartsANewLine() throws {
        let curve = MemoryCurve(info([answer(2, stability: 6), answer(5, stability: 3), answer(1, stability: nil, rating: nil)]), now: now)
        #expect(curve.lines.count == 2)
        let last = try #require(curve.lines.last)
        #expect(last.first?.chance == 1)
        #expect(last.last?.date == now)
    }

    @Test func theReasonFitsTheChance() {
        #expect(WhyNow(info([])) == .new)
        #expect(WhyNow(info([answer(0, stability: 1, interval: 600)], interval: 0)) == .learning)
        #expect(WhyNow(info([answer(3, stability: 3)], chance: 0.89)) == .right(chance: 0.89, goal: 0.9))
        #expect(WhyNow(info([answer(9, stability: 3)], chance: 0.7)) == .late(chance: 0.7, goal: 0.9))
        #expect(WhyNow(info([answer(1, stability: 9)], chance: 0.98)) == .early(chance: 0.98, goal: 0.9))
    }
}

@MainActor
@Suite("Earlier answers")
struct AnswerBookTests {
    private let book: AnswerBook = {
        let folder = URL.temporaryDirectory.appending(path: "AnswerBookTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        return AnswerBook(folder: { folder })
    }()

    private func ink(_ x: CGFloat = 0) -> PKDrawing {
        let points = [0, 30, 60].map { step in
            PKStrokePoint(
                location: CGPoint(x: x + step, y: 40), timeOffset: 0, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 1
            )
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))])
    }

    private func position(_ card: Int64, reviewed: Int, undone: Int = 0) -> InkNotebook.Position {
        InkNotebook.Position(cardId: CardID(card), reviewed: reviewed, undone: undone)
    }

    @Test func onlyTheNewestStay() throws {
        for day in 0..<15 {
            try book.add(ink(), on: CardID(1), rating: .good, date: Date(timeIntervalSince1970: Double(day) * 86_400))
        }
        let kept = book.answers(of: CardID(1))
        #expect(kept.count == AnswerBook.limit)
        #expect(kept.first?.date == Date(timeIntervalSince1970: 14 * 86_400))
        #expect(book.answers(of: CardID(2)).isEmpty)
    }

    @Test func anAnswerIsKeptWithItsRatingAndAnUndoneOneIsNot() throws {
        let defaults = try #require(UserDefaults(suiteName: "AnswerBookTests-\(UUID().uuidString)"))
        let model = InkModel(defaults: defaults, supportsPencil: true, book: book)
        model.move(to: position(1, reviewed: 0))
        model.record(ink(), on: .card)
        // First the count rises, then the next card comes.
        model.move(to: position(1, reviewed: 1), rating: .hard)
        model.move(to: position(2, reviewed: 1), rating: .hard)
        let kept = try #require(model.earlierAnswers(of: CardID(1)).first)
        #expect(kept.rating == .hard)
        #expect(kept.drawing()?.strokes.count == 1)
        #expect(!model.hasWriting)

        model.move(to: position(2, reviewed: 0, undone: 1))
        model.move(to: position(1, reviewed: 0, undone: 1))
        #expect(model.earlierAnswers(of: CardID(1)).isEmpty)
        #expect(model.hasWriting)
    }

    @Test func aCardWithoutWritingLeavesNothing() throws {
        let defaults = try #require(UserDefaults(suiteName: "AnswerBookTests-\(UUID().uuidString)"))
        let model = InkModel(defaults: defaults, supportsPencil: true, book: book)
        model.move(to: position(1, reviewed: 0))
        model.move(to: position(1, reviewed: 1))
        #expect(model.earlierAnswers(of: CardID(1)).isEmpty)
    }
}
