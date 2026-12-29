//
//  FileSideTests.swift
//  AmgiAppTests
//

import CoreGraphics
import SwiftUI
import Testing
@testable import SubjectsFeature

/// The second file at one of the four sides, chosen or carried there.
@Suite("The side of the second file")
struct FileSideTests {
    private static let sizes = [CGSize(width: 1366, height: 940), CGSize(width: 1024, height: 1290)]

    /// The two files fill the screen together, and neither covers the other.
    @Test(arguments: FileSide.allCases, sizes)
    func bothFillTheScreen(side: FileSide, size: CGSize) {
        for share in [0.1, 0.5, 0.62, 0.9] {
            let second = side.rect(of: share, in: size), room = side.room(of: share, in: size)
            let first = CGRect(
                x: room.leading, y: room.top, width: size.width - room.leading - room.trailing, height: size.height - room.top - room.bottom
            )
            #expect(!second.insetBy(dx: 0.01, dy: 0.01).intersects(first.insetBy(dx: 0.01, dy: 0.01)))
            #expect((second.width * second.height + first.width * first.height - size.width * size.height).magnitude < 1)
            #expect(min(first.width, second.width, first.height, second.height) > 270)
            // The line between them says how much the first one has.
            #expect((side.share(at: side.line(of: second), in: size) - FileShare.near(share)).magnitude < 0.001)
        }
    }

    @Test func eachWayToHoldTheIPadHasItsOwnUsualSide() {
        #expect(FileSide.usual(in: Self.sizes[0]) == .right && FileSide.usual(in: Self.sizes[1]) == .bottom)
        #expect(FileSide.wideKey != FileSide.tallKey)
        #expect(Set(FileSide.allCases.map(\.symbol)).count == 4 && Set(FileSide.allCases.map(\.label)).count == 4)
    }

    /// The video uses the same four sides, under the same names.
    @Test func theVideoHasTheSameSides() {
        #expect(FileSide.allCases.allSatisfy { VideoDock(rawValue: $0.rawValue)?.side == $0 })
        #expect(VideoDock.window.side == nil)
    }

    // MARK: With a finger

    private func near(_ x: CGFloat, _ y: CGFloat, from now: FileSide) -> FileSide? {
        let size = Self.sizes[0]
        return FileSide.near(CGPoint(x: size.width * x, y: size.height * y), in: size, from: now)
    }

    /// Its bar is at the top, so it goes to the other side along the top edge.
    @Test func fromTheRight() {
        #expect(near(0.9, 0.03, from: .right) == nil && near(0.75, 0.03, from: .right) == nil)
        #expect(near(0.5, 0.03, from: .right) == .top)
        #expect(near(0.2, 0.03, from: .right) == .left && near(0.05, 0.02, from: .right) == .left)
        #expect(near(0.85, 0.9, from: .right) == .bottom)
        // In the middle it stays where it is.
        #expect(near(0.5, 0.5, from: .right) == nil)
    }

    @Test func fromTheLeft() {
        #expect(near(0.1, 0.03, from: .left) == nil && near(0.5, 0.03, from: .left) == .top)
        #expect(near(0.8, 0.03, from: .left) == .right && near(0.1, 0.95, from: .left) == .bottom)
    }

    @Test func fromBelowAndAbove() {
        #expect(near(0.5, 0.5, from: .bottom) == nil && near(0.5, 0.9, from: .bottom) == nil)
        #expect(near(0.5, 0.1, from: .bottom) == .top && near(0.05, 0.01, from: .bottom) == .top)
        #expect(near(0.05, 0.4, from: .bottom) == .left && near(0.95, 0.4, from: .bottom) == .right)
        #expect(near(0.5, 0.05, from: .top) == nil && near(0.5, 0.8, from: .top) == .bottom && near(0.9, 0.3, from: .top) == .right)
        #expect(FileSide.near(.zero, in: .zero, from: .top) == nil)
    }
}
