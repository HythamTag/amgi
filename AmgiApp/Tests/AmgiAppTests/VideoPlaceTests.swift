//
//  VideoPlaceTests.swift
//  AmgiAppTests
//

import CoreGraphics
import Foundation
import Testing
@testable import SubjectsFeature

/// Where the small window of the video goes when a finger pulls it.
@Suite("The window of the video")
struct VideoPlaceTests {
    private let wide = CGSize(width: 1366, height: 930)
    private static let rooms = [CGSize(width: 1366, height: 930), CGSize(width: 1024, height: 1270), CGSize(width: 500, height: 400)]

    @Test(arguments: rooms, [false, true])
    func itNeverLeavesTheRoom(room: CGSize, showsList: Bool) {
        let inside = CGRect(origin: .zero, size: room).insetBy(dx: VideoPlace.margin - 0.1, dy: VideoPlace.margin - 0.1)
        for x in [0, 0.3, 1] as [CGFloat] {
            for way in [CGSize(width: 700, height: 600), CGSize(width: -700, height: -600), CGSize(width: 40, height: -90)] {
                var place = VideoPlace()
                (place.x, place.y) = (x, 1 - x)
                #expect(inside.contains(place.moved(by: way, in: room, showsList: showsList).rect(in: room, showsList: showsList)))
                #expect(inside.contains(place.resized(by: way, at: place.corner, in: room, showsList: showsList).rect(in: room, showsList: showsList)))
                #expect(inside.contains(place.scaled(by: 2.5, in: room, showsList: showsList).rect(in: room, showsList: showsList)))
            }
        }
    }

    @Test func theCornerAcrossStays() {
        let place = VideoPlace(), old = place.rect(in: wide, showsList: false)
        let new = place.resized(by: CGSize(width: 100, height: 0), at: place.corner, in: wide, showsList: false).rect(in: wide, showsList: false)
        #expect(new.width == old.width + 100 && new.origin == old.origin)
        let taller = place.resized(by: CGSize(width: 0, height: 80), at: place.corner, in: wide, showsList: true)
        #expect((taller.list - 380).magnitude < 1.1 && taller.width == 380)
    }

    @Test func itGoesToTheEdgeAndBehindIt() {
        let place = VideoPlace()
        #expect(place.moved(by: CGSize(width: 20, height: 700), in: wide, showsList: false).settled(in: wide, showsList: false).x == 0)
        #expect(place.hides(after: CGSize(width: -260, height: 0), in: wide, showsList: false) == true)
        #expect(place.hides(after: CGSize(width: -100, height: 0), in: wide, showsList: false) == nil)
    }

    @Test func itComesBackWhereItWas() throws {
        let defaults = try #require(UserDefaults(suiteName: "video-place"))
        defaults.removePersistentDomain(forName: "video-place")
        #expect(VideoPlace.saved(in: defaults) == VideoPlace())
        let place = VideoPlace(x: 1, y: 0.25, width: 512, list: 180)
        place.save(in: defaults)
        #expect(VideoPlace.saved(in: defaults) == place)
    }
}
