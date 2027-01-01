//
//  VideoDockTests.swift
//  AmgiAppTests
//

import CoreGraphics
import SwiftUI
import Testing
@testable import SubjectsFeature

/// The video at one of the four edges, and the slides beside it.
@Suite("The video at an edge")
struct VideoDockTests {
    private static let edges: [VideoDock] = [.left, .right, .top, .bottom]
    private static let sizes = [CGSize(width: 1366, height: 940), CGSize(width: 1024, height: 1290)]

    /// Nothing is covered, and nothing is left over between them.
    @Test(arguments: edges, sizes)
    func theSlidesMakeRoom(dock: VideoDock, size: CGSize) {
        for isBare in [false, true] {
            for share in [0.1, 0.55, 0.9] {
                let video = dock.rect(of: share, in: size, isBare: isBare), room = dock.room(of: share, in: size, isBare: isBare)
                let slides = CGRect(
                    x: room.leading, y: room.top, width: size.width - room.leading - room.trailing, height: size.height - room.top - room.bottom
                )
                #expect(!video.insetBy(dx: 0.01, dy: 0.01).intersects(slides.insetBy(dx: 0.01, dy: 0.01)))
                #expect((video.union(slides).width - size.width).magnitude < 0.01 && (video.union(slides).height - size.height).magnitude < 0.01)
                #expect((video.width * video.height + slides.width * slides.height - size.width * size.height).magnitude < 1)
                #expect(slides.width > 290 && slides.height > 270, "The slides stay large enough")
            }
        }
    }

    /// Without its list the video takes no more height than its picture needs.
    @Test func withoutAListItIsLow() {
        let size = Self.sizes[1]
        let bare = VideoDock.top.rect(of: 0.3, in: size, isBare: true), full = VideoDock.top.rect(of: 0.3, in: size, isBare: false)
        #expect(bare.height == VideoPlace.header + 576 && full.height > bare.height + 200)
        // At the lower edge the bar of the iPad needs room too.
        #expect(VideoDock.bottom.rect(of: 0.3, in: size, isBare: true).height == bare.height + 20)
        let withCaptions = VideoDock.top.rect(of: 0.3, in: size, isBare: true, captionHeight: 48)
        #expect(withCaptions.height == bare.height + 48)
        #expect(VideoDock.top.room(of: 0.3, in: size, isBare: true, captionHeight: 48).top == withCaptions.height)
    }

    /// The line goes where the finger puts it.
    @Test(arguments: edges)
    func theLineFollowsTheFinger(dock: VideoDock) {
        let size = Self.sizes[0], length = dock.isAcross ? size.width : size.height
        let line = length * 0.4, share = dock.share(at: line, in: size)
        #expect((dock.line(of: dock.rect(of: share, in: size, isBare: false)) - line).magnitude < 0.01)
        #expect(dock.share(at: -50, in: size) >= 0.3 && dock.share(at: length + 50, in: size) <= 0.7)
    }

    // MARK: With a finger

    /// A push over an edge counts, and a throw into a corner does not.
    @Test func aPushOverAnEdgeCounts() {
        let room = CGSize(width: 1366, height: 860), window = VideoPlace().window(in: room, showsList: false).rect(in: room)
        func dock(_ x: CGFloat, _ y: CGFloat, finger: CGPoint = CGPoint(x: 600, y: 400)) -> VideoDock? {
            WindowPlace.dock(of: window.offsetBy(dx: x, dy: y), finger: finger, in: room)
        }
        let left = VideoPlace.margin - window.minX, top = VideoPlace.margin - window.minY
        #expect(dock(0, 0) == nil && dock(left - 60, top - 30) == nil && dock(left + 400, top + 200) == nil)
        #expect(dock(left - 150, top + 200) == .left)
        #expect(dock(room.width - window.maxX + 150, top + 200) == .right)
        #expect(dock(left + 400, top - 60) == .top)
        #expect(dock(left + 400, room.height - window.maxY + 130) == .bottom)
        // Over two edges at once: the one it was pushed further over.
        #expect(dock(left - 200, top - 46) == .left && dock(left - 145, top - 90) == .top)
        // Who holds it at its left end arrives there long before the window.
        #expect(dock(left - 20, top + 200, finger: CGPoint(x: 10, y: 300)) == .left)
    }

    @Test func itIsRememberedByItsName() {
        #expect(VideoDock.allCases.allSatisfy { VideoDock(rawValue: $0.rawValue) == $0 })
        #expect(Set(VideoDock.allCases.map(\.symbol)).count == 5)
        #expect(VideoDock.window.room(of: 0.5, in: Self.sizes[0], isBare: false) == EdgeInsets())
    }
}
