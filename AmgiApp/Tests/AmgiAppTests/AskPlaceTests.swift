//
//  AskPlaceTests.swift
//  AmgiAppTests
//

import CoreGraphics
@testable import SubjectsFeature
import Testing

/// Where the answers open, on an iPad on its side.
struct AskPlaceTests {
    private let room = CGSize(width: 1376, height: 850), wish = CGSize(width: 400, height: 500)

    private func place(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> AskPlace {
        AskPlace(for: wish, beside: CGRect(x: x, y: y, width: width, height: height), in: room)
    }

    @Test func itOpensAtTheRight() {
        let found = place(100, 200, 400, 80)
        #expect(found.rect == CGRect(x: 514, y: 200, width: 400, height: 500) && !found.isAbove)
    }

    @Test func itOpensAtTheLeftOfAPieceAtTheRight() {
        let found = place(900, 200, 400, 80)
        #expect(found.rect.maxX == 886 && found.rect.minY == 200)
    }

    @Test func itOpensBelowOrAboveAWideOne() {
        let below = place(100, 60, 1200, 100)
        #expect(below.rect.minY == 174 && below.rect.height == 500 && !below.isAbove)
        let above = place(100, 640, 1200, 100)
        #expect(above.rect.maxY == 626 && above.isAbove)
        // There it is as high as there is room.
        let less = place(100, 380, 1200, 60)
        #expect(less.rect.minY == 454 && less.rect.height == 384)
    }

    @Test func aLoopAroundEverythingLeavesTheFarCorner() {
        let found = place(20, 20, 1300, 700)
        #expect(found.rect.maxX == room.width - AskPlace.margin || found.rect.minX == AskPlace.margin)
        #expect(CGRect(origin: .zero, size: room).contains(found.rect))
    }

    @Test func allOfItIsAlwaysSeen() {
        let screen = CGRect(origin: .zero, size: room)
        for x in stride(from: CGFloat(0), to: 1300, by: 130) {
            for y in stride(from: CGFloat(0), to: 800, by: 100) {
                for width in [CGFloat(20), 300, 900] {
                    let found = place(x, y, width, 60).rect
                    #expect(screen.contains(found) && found.height >= 320, "loop at \(x) \(y), \(width) wide")
                }
            }
        }
        // The keyboard comes up.
        let small = AskPlace.kept(CGRect(x: 1200, y: 600, width: 400, height: 500), in: CGSize(width: 1376, height: 420))
        #expect(small == CGRect(x: 964, y: 12, width: 400, height: 396))
    }

    @Test func resizingADockedPanelLeavesEnoughRoomToRead() {
        let besideVideo = CGSize(width: 640, height: 900)
        #expect(AskPlace.dockShare(0.7, on: .left, in: besideVideo) == 0.5625)
        #expect(AskPlace.dockShare(0.4, on: .right, in: besideVideo) == 0.4)
        #expect(AskPlace.dockShare(0.7, on: .bottom, in: besideVideo) < 0.67)
        let narrow = CGSize(width: 350, height: 900)
        #expect(AskPlace.dockShare(0.7, on: .right, in: narrow) == 0.35)
    }

    @Test func aFloatingPanelKeepsItsOppositeCornerWhenResized() {
        let place = WindowPlace(x: 0.2, y: 0.3, width: 360, height: 440), old = place.rect(in: room)
        let resized = place.resized(by: CGSize(width: 100, height: 80), at: place.corner, in: room, minimum: CGSize(width: 320, height: 320))
        let new = resized.rect(in: room)
        #expect((new.minX - old.minX).magnitude < 0.1 && (new.minY - old.minY).magnitude < 0.1)

        let smaller = place.resized(by: CGSize(width: -1000, height: -1000), at: place.corner, in: room, minimum: CGSize(width: 320, height: 320))
        #expect(smaller.rect(in: room).size == CGSize(width: 320, height: 320))
    }

    @Test func aFloatingPanelMovesAndDocksLikeTheVideoWindow() {
        let place = WindowPlace(x: 0.1, y: 0.4, width: 360, height: 440)
        let moved = place.moved(by: CGSize(width: -100, height: 0), in: room).settled(in: room)
        #expect(moved.x == 0)

        let window = place.rect(in: room).offsetBy(dx: -100, dy: 0)
        #expect(WindowPlace.dock(of: window, finger: CGPoint(x: 10, y: 300), in: room) == .left)
    }
}
