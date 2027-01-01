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

    @Test func aSharedSideMakesOneColumnWithARowDivider() throws {
        for side in [VideoDock.left, .right] {
            let column = try #require(AskPlace.column(in: room, video: side, videoShare: 0.6, ask: side))
            #expect(abs(column.width - room.width * 0.4) < 0.01)
            let height = AskPlace.videoHeight(in: column.size, share: 0.65)
            #expect(height >= 180 && column.height - height >= 320)
            #expect(AskPlace.column(in: room, video: side, videoShare: 0.6, ask: .window) == nil)
        }
    }

    @Test func resizeGripsStayClearOfCloseAndTheComposer() {
        for x in [0.0, 0.25, 0.75, 1.0] {
            for y in [0.0, 0.75, 1.0] {
                let place = WindowPlace(x: CGFloat(x), y: CGFloat(y), width: 280, height: 320)
                let rect = place.rect(in: room)
                for point in [place.corner, .bottom] {
                    let center = WindowPlace.gripCenter(point, on: rect, in: room)
                    #expect(center.y - 22 >= rect.maxY - WindowPlace.gripInset)
                }
            }
        }
    }

    @Test func scrollingAndPerpendicularPinchesDoNotResizeTheDock() {
        let hold = Grip.Hold(isChosen: true, canMove: false, takesTwo: true, needsSpread: true)
        var grip = Grip(hold, at: [.zero, CGPoint(x: 0, y: 80)])
        var scroll = grip
        #expect(scroll.move(to: [CGPoint(x: 0, y: 20), CGPoint(x: 0, y: 100)]) == .fail)
        #expect(grip.move(to: [.zero, CGPoint(x: 0, y: 105)]) == .start)
        #expect(grip.dockGrowth(across: true, span: 300) == 0)
        #expect(grip.dockGrowth(across: false, span: 300) == 25)
    }

    @Test func aFloatingPanelKeepsItsOppositeCornerWhenResized() {
        let place = WindowPlace(x: 0.2, y: 0.3, width: 360, height: 440), old = place.rect(in: room)
        let resized = place.resized(by: CGSize(width: 100, height: 80), from: place.corner, in: room, minimum: CGSize(width: 320, height: 320))
        let new = resized.rect(in: room)
        #expect((new.minX - old.minX).magnitude < 0.1 && (new.minY - old.minY).magnitude < 0.1)

        let smaller = place.resized(by: CGSize(width: -1000, height: -1000), from: place.corner, in: room, minimum: CGSize(width: 320, height: 320))
        #expect(smaller.rect(in: room).size == CGSize(width: 320, height: 320))
    }

    @Test func aFloatingPanelMovesAndDocksLikeTheVideoWindow() {
        let place = WindowPlace(x: 0.1, y: 0.4, width: 360, height: 440)
        let moved = place.moved(by: CGSize(width: -100, height: 0), in: room).settled(in: room)
        #expect(moved.x == 0)

        let window = place.rect(in: room).offsetBy(dx: -100, dy: 0)
        #expect(WindowPlace.dock(of: window, finger: CGPoint(x: 10, y: 300), in: room) == .left)
    }

    @Test func twoFingersResizeLikeAMapBox() {
        let start = WindowPlace(x: 0.5, y: 0.5, width: 400, height: 300)
        let minimum = CGSize(width: 280, height: 180)
        func pinch(_ a: CGPoint, _ b: CGPoint) -> CGRect {
            var grip = Grip(.init(isChosen: true, canMove: false, takesTwo: true), at: [.zero, a])
            #expect(grip.move(to: [.zero, b]) == .start)
            return start.pinched(grip, in: room, minimum: minimum).rect(in: room)
        }
        let old = start.rect(in: room)
        let wide = pinch(CGPoint(x: 100, y: 0), CGPoint(x: 160, y: 0))
        #expect(wide.width == 460 && wide.height == old.height && wide.minX == old.minX)
        let high = pinch(CGPoint(x: 0, y: 120), CGPoint(x: 0, y: 80))
        #expect(high.height == 260 && high.width == old.width && high.minY == old.minY)
        let both = pinch(CGPoint(x: 100, y: 100), CGPoint(x: 150, y: 150))
        #expect(abs(both.width - 600) < 0.01 && abs(both.height - 450) < 0.01)
    }

    @Test func oneFingerScrollDoesNotResizeAndTheSecondFingerCanJoin() {
        let first = Grip.Hold(isChosen: true, canMove: false)
        var scroll = Grip(first, at: [.zero])
        #expect(scroll.move(to: [CGPoint(x: 0, y: 20)]) == .fail)
        var pinch = Grip(first, at: [.zero])
        let two = Grip.Hold(isChosen: true, canMove: false, takesTwo: true)
        #expect(pinch.add([.zero, CGPoint(x: 100, y: 0)], two) == .wait)
        #expect(pinch.move(to: [.zero, CGPoint(x: 130, y: 100)]) == .start)
        #expect(pinch.way() == .wide)
        let size = pinch.resizing(CGSize(width: 300, height: 200))
        #expect(size.width > 350 && size.height == 200)
    }

    @Test func edgeBarsResizeIndependentlyAndRemainReachable() {
        let start = WindowPlace(x: 0.5, y: 0.5, width: 400, height: 300)
        let minimum = CGSize(width: 280, height: 180)
        let drag = CGSize(width: -55, height: 45)
        let left = start.resized(by: drag, from: .left, in: room, minimum: minimum)
        let down = start.resized(by: drag, from: .bottom, in: room, minimum: minimum)
        #expect(left.width == 455 && left.height == 300 && down.width == 400 && down.height == 345)
        let size = CGSize(width: 340, height: 400)
        let full = start.scaled(by: 4, in: size, minimum: minimum).rect(in: size)
        for point in SizePoint.allCases {
            let center = WindowPlace.gripCenter(point, on: full, in: size)
            #expect((22...318).contains(center.x) && (22...378).contains(center.y))
        }
    }
}
