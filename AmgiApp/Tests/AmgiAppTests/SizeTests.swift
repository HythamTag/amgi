//
//  SizeTests.swift
//  AmgiAppTests
//

import CoreGraphics
import Foundation
import Testing
@testable import SubjectsFeature

/// The eight points around a thing, and two fingers on it.
@MainActor
@Suite("Another size", .serialized)
struct SizeTests {
    private let page = CGRect(x: 0, y: 0, width: 1000, height: 1414)
    private let rect = CGRect(x: 300, y: 400, width: 200, height: 100)
    private let screen = CGSize(width: 1000, height: 700)

    private var note: PageItem { PageItem(page: 0, rect: rect, content: .note(TypedText(plain: "ask"))) }
    private var picture: PageItem { PageItem(page: 0, rect: rect, content: .picture(file: "a.jpg", source: nil)) }

    private func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5 && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5
    }

    // MARK: The points

    @Test func eachPointCanBeCaught() {
        for size in [CGSize(width: 200, height: 100), CGSize(width: 90, height: 24), CGSize(width: 12, height: 12)] {
            let thing = CGRect(origin: CGPoint(x: 300, y: 200), size: size), frame = SizePoint.frame(around: thing)
            for point in SizePoint.allCases {
                let hold = Grip.Hold.at([point.point(of: frame)], thing, isChosen: true, points: SizePoint.allCases, screen: screen)
                #expect(hold?.point == point, "\(point) around \(size)")
            }
            // Its middle moves it, however small it is.
            let middle = Grip.Hold.at([CGPoint(x: thing.midX, y: thing.midY)], thing, isChosen: true, points: SizePoint.allCases, screen: screen)
            #expect(middle?.point == nil && middle?.isBeside == false, "\(size)")
        }
    }

    @Test func aNoteTakesEverySize() {
        let move = CGSize(width: 40, height: 60)
        #expect(same(note.resized(from: .right, by: move, on: page).rect, CGRect(x: 300, y: 400, width: 240, height: 100)))
        #expect(same(note.resized(from: .bottom, by: move, on: page).rect, CGRect(x: 300, y: 400, width: 200, height: 160)))
        #expect(same(note.resized(from: .bottomRight, by: move, on: page).rect, CGRect(x: 300, y: 400, width: 240, height: 160)))
        // At the left and above, the other side stays.
        let back = CGSize(width: -40, height: -60)
        #expect(same(note.resized(from: .left, by: back, on: page).rect, CGRect(x: 260, y: 400, width: 240, height: 100)))
        #expect(same(note.resized(from: .top, by: back, on: page).rect, CGRect(x: 300, y: 340, width: 200, height: 160)))
        #expect(same(note.resized(from: .topLeft, by: back, on: page).rect, CGRect(x: 260, y: 340, width: 240, height: 160)))
        // Never beyond the page, and never away.
        #expect(page.insetBy(dx: -0.5, dy: -0.5).contains(note.resized(from: .bottomRight, by: CGSize(width: 5000, height: 5000), on: page).rect))
        let tiny = note.resized(from: .topLeft, by: CGSize(width: 5000, height: 5000), on: page).rect
        #expect(tiny.width >= 40 && tiny.height >= 40 && abs(tiny.maxX - rect.maxX) < 0.5)
    }

    @Test func aCornerKeepsTheShapeOfAPicture() {
        let large = picture.resized(from: .bottomRight, by: CGSize(width: 100, height: 0), on: page).rect
        #expect(same(large, CGRect(x: 300, y: 400, width: 300, height: 150)))
        #expect(same(picture.resized(from: .right, by: CGSize(width: 100, height: 0), on: page).rect, CGRect(x: 300, y: 400, width: 300, height: 100)))
        #expect(same(picture.resized(from: .top, by: CGSize(width: 0, height: -50), on: page).rect, CGRect(x: 300, y: 350, width: 200, height: 150)))
        // Back to how it is in its file.
        let wide = picture.resized(from: .right, by: CGSize(width: 100, height: 0), on: page)
        #expect(abs(wide.fittedToContent(CGSize(width: 800, height: 400)).rect.height - 150) < 0.5)
    }

    @Test func typedWordsBreakAnewOrGetLargerLetters() throws {
        let words = "the value of a state is what comes now and what comes later"
        let text = PageItem(page: 0, rect: rect, content: .text(TypedText(plain: words))).fitted()
        let wide = text.resized(from: .right, by: CGSize(width: 200, height: 0), on: page)
        #expect(abs(wide.rect.width - 400) < 0.5 && wide.rect.height < text.rect.height)
        #expect(wide.text?.size == text.text?.size)
        let high = text.resized(from: .bottom, by: CGSize(width: 0, height: text.rect.height), on: page)
        #expect(try #require(high.text?.size) > (try #require(text.text?.size)) * 1.5)
        // One line stays one line.
        let line = PageItem(page: 0, rect: rect, content: .text(TypedText(plain: "Bellman equation"))).fittedToContent(nil)
        for factor in [0.6, 0.8, 1.3, 2.1] {
            let new = line.scaled(by: factor, on: page), one = try #require(new.text)
            #expect(new.wordsWidth >= one.width - 1, "\(factor)")
        }
    }

    @Test func emptyRoomGoesAway() {
        let text = PageItem(page: 0, rect: CGRect(x: 100, y: 100, width: 600, height: 60), content: .text(TypedText(plain: "Bellman")))
        let new = text.fittedToContent(nil)
        #expect(new.rect.width < 200 && new.rect.origin == text.rect.origin)
        #expect(new.fittedToContent(nil) == new)
    }

    // MARK: Two fingers

    @Test func theWayTheyLieSaysWhatChanges() {
        let start = CGPoint(x: 400, y: 400)
        func way(_ x: CGFloat, _ y: CGFloat, isStrict: Bool = false) -> PinchWay {
            PinchWay([start, CGPoint(x: start.x + x, y: start.y + y)], isStrict: isStrict)
        }
        #expect(way(200, 20) == .wide && way(-200, 60) == .wide)
        #expect(way(20, 200) == .high && way(-60, -200) == .high)
        #expect(way(150, 150) == .both && way(100, -160) == .both)
        // A photo that looks pressed is seldom what someone wants.
        #expect(way(200, 80, isStrict: true) == .both && way(200, 20, isStrict: true) == .wide)
    }

    @Test func besideEachOtherOnlyTheWidthChanges() throws {
        let points = [CGPoint(x: 340, y: 450), CGPoint(x: 460, y: 455)]
        var grip = Grip(try #require(Grip.Hold.at(points, rect, isChosen: true, points: [], screen: screen)), at: points)
        #expect(grip.move(to: [CGPoint(x: 310, y: 450), CGPoint(x: 490, y: 455)]) == .start)
        #expect(grip.way() == .wide && abs(grip.growth - 60) < 0.5)
        let new = note.stretched(.wide, by: grip.growth, on: page).rect
        #expect(abs(new.width - 260) < 1 && abs(new.height - 100) < 0.5 && abs(new.midX - rect.midX) < 0.5)
        let high = note.stretched(.high, by: 40, moved: CGSize(width: 10, height: 0), on: page).rect
        #expect(same(high, CGRect(x: 310, y: 380, width: 200, height: 140)))
    }

    /// What someone wrote on a picture becomes wider with it.
    @Test func whatLiesOnAPictureIsStretchedToo() {
        let way = picture.resized(from: .right, by: CGSize(width: 100, height: 0), on: page).way(from: picture)
        #expect(abs(way.a - 1.5) < 0.001 && abs(way.d - 1) < 0.001)
        #expect(CGPoint(x: 500, y: 450).applying(way) == CGPoint(x: 600, y: 450))
    }
}
