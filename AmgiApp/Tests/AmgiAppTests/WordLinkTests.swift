import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import SubjectsFeature

@Suite("Names of boxes in the slides", .serialized)
@MainActor
struct WordLinkTests {
    private let files: SubjectFiles
    private let subject: Subject

    init() throws {
        files = SubjectFiles(root: URL.temporaryDirectory.appending(path: "words-\(UUID().uuidString)", directoryHint: .isDirectory))
        subject = try files.create("Robots")
    }

    private func found(_ names: [String], in text: String) -> [String] {
        MapWords(names).hits(in: text).map { (text as NSString).substring(with: $0.range) }
    }

    @Test func aLongNameWinsAndEveryNameComesOnce() {
        #expect(found(["Policy", "Policy Gradient"], in: "a policy gradient, the policy, all policies") == ["policy gradient", "policy"])
        #expect(found(["Markov Decision Process (MDP)"], in: "MDPs are nice") == ["MDPs"])
        #expect(found(["Actor Critic"], in: "the actor. Critic says") == [])
        #expect(found(["Summary", "TD"], in: "Summary of the td") == [])
    }

    /// 960 × 540 points, so one point is a little more than one on paper.
    private func lecture(_ pages: [String]) throws -> SubjectFile {
        let url = subject.url.appending(path: "Lecture.pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 960, height: 540)).writePDF(to: url) { context in
            for text in pages {
                context.beginPage()
                text.draw(at: CGPoint(x: 96, y: 270), withAttributes: [.font: UIFont.systemFont(ofSize: 30)])
            }
        }
        return try #require(files.contents(of: subject).documents.first)
    }

    private func document(_ file: SubjectFile) -> DocumentModel {
        let model = DocumentModel(file: file, folder: files.writing(on: file, of: subject), subject: subject.id)
        model.maps = SubjectMaps(files: files, subject: subject)
        return model
    }

    @Test func aWordOnASlideLeadsToItsBox() async throws {
        let file = try lecture(["The baseline has no bias", "Nothing here", "Kalman filter"])
        let baseline = MapBox(title: "Baseline", parts: [MapPart(.words(TypedText(plain: "less noise")))]), empty = MapBox(title: "Kalman Filter")
        let map = try files.createMap("Ideas", in: subject) { map in
            map.add(baseline, under: map.middle.id)
            map.add(empty, under: map.middle.id)
        }
        let model = document(file)
        await model.words.load(for: model, isOn: true)
        #expect(model.words.round != nil)
        let links = model.words.links(on: 0, of: model), link = try #require(links.first)
        #expect(links.count == 1)
        #expect(link.id == baseline.id)
        #expect(link.map.id == map.id)
        #expect(link.rect.minX > 130 && link.rect.minX < 230, "\(link.rect)")
        #expect(link.rect.minY > 250 && link.rect.maxY < 360, "\(link.rect)")
        #expect(model.words.links(on: 1, of: model).isEmpty)
        // A box with nothing but a name has nothing to tell.
        #expect(model.words.links(on: 2, of: model).isEmpty)

        await model.words.load(for: model, isOn: false)
        #expect(model.words.round == nil)
        #expect(model.words.links(on: 0, of: model).isEmpty)
    }

    @Test func aBoxDoesNotPointAtItsOwnSlide() async throws {
        let file = try lecture(["Baseline", "x", "x", "x", "x", "the baseline again"]), model = document(file)
        var box = MapBox(title: "Baseline")
        box.slide = model.source(page: 0)
        _ = try files.createMap("Ideas", in: subject) { [box] map in map.add(box, under: map.middle.id) }
        await model.words.load(for: model, isOn: true)
        #expect(model.words.links(on: 0, of: model).isEmpty)
        #expect(model.words.links(on: 5, of: model).map(\.id) == [box.id])
    }

    @Test func aWordOnNearlyEverySlideSaysNothing() async throws {
        let file = try lecture((1...14).map { "Robots, slide \($0)" })
        _ = try files.createMap("Ideas", in: subject) { map in
            map.add(MapBox(title: "Robots", parts: [MapPart(.words(TypedText(plain: "machines")))]), under: map.middle.id)
        }
        let model = document(file)
        await model.words.load(for: model, isOn: true)
        #expect(model.words.links(on: 3, of: model).isEmpty)
    }
}
