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
                let minimum = VideoPlace.minimum(showsList: showsList)
                var place = VideoPlace().window(in: room, showsList: showsList)
                (place.x, place.y) = (x, 1 - x)
                #expect(inside.contains(place.moved(by: way, in: room).rect(in: room)))
                #expect(inside.contains(place.resized(by: way, from: place.corner, in: room, minimum: minimum).rect(in: room)))
                #expect(inside.contains(place.scaled(by: 2.5, in: room, minimum: minimum).rect(in: room)))
            }
        }
    }

    @Test func theCornerAcrossStays() {
        let place = VideoPlace().window(in: wide, showsList: false)
        let old = place.rect(in: wide), minimum = VideoPlace.minimum(showsList: false)
        let new = place.resized(by: CGSize(width: 100, height: 0), from: place.corner, in: wide, minimum: minimum).rect(in: wide)
        #expect(new.width == old.width + 100 && new.height == old.height && new.origin == old.origin)
        let list = VideoPlace().window(in: wide, showsList: true)
        let taller = list.resized(by: CGSize(width: 0, height: 80), from: list.corner, in: wide, minimum: VideoPlace.minimum(showsList: true))
        #expect(taller.height == list.height + 80 && taller.width == list.width)
    }

    @Test func itGoesToTheEdge() {
        let place = VideoPlace().window(in: wide, showsList: false)
        #expect(place.moved(by: CGSize(width: 20, height: 700), in: wide).settled(in: wide).x == 0)
    }

    @Test func itComesBackWhereItWas() throws {
        let defaults = try #require(UserDefaults(suiteName: "video-place"))
        defaults.removePersistentDomain(forName: "video-place")
        #expect(VideoPlace.saved(in: defaults) == VideoPlace())
        defaults.set([1.0, 0.25, 512, 180], forKey: "video.place")
        var place = VideoPlace(x: 1, y: 0.25, width: 512, list: 180)
        #expect(VideoPlace.saved(in: defaults) == place)
        place.pictureHeight = 250
        place.transcriptHeight = 480
        #expect(place.window(in: wide, showsList: false, captionHeight: 40).height == 290)
        #expect(place.window(in: wide, showsList: true, captionHeight: 40).height == 520)
        place.save(in: defaults)
        #expect(VideoPlace.saved(in: defaults) == place)
    }
}
