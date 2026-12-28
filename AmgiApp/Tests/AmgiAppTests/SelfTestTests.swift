import CoreGraphics
import Foundation
import PencilKit
import Testing
import UIKit
@testable import Handwriting
@testable import SubjectsFeature

/// What "Practice" finds to test someone with, and how it opens.
@Suite("Testing oneself")
@MainActor
struct SelfTestTests {
    private let files: SubjectFiles
    private let subject: Subject

    init() throws {
        files = SubjectFiles(root: URL.temporaryDirectory.appending(path: "self-\(UUID().uuidString)", directoryHint: .isDirectory))
        subject = try files.create("Robots")
    }

    private func words(_ text: String) -> [MapPart] { [MapPart(.words(TypedText(plain: text)))] }

    private func map(boxes: Int) -> MindMap {
        var map = MindMap(title: "Middle", center: .zero)
        let middle = map.middle.id
        map.setBoxes(map.boxes + (0..<boxes).map { MapBox(parent: middle, title: "Box \($0)", parts: words("Body")) })
        return map
    }

    @Test func aMapAsksForItsFullBoxes() throws {
        let file = try files.createMap("Value", in: subject) { _ in }
        var index = WritingIndex()
        index.map = map(boxes: 3)
        let tests = SelfTest.all(in: file, index) { _ in false }
        #expect(tests.map(\.kind) == [.map(boxes: 3)])
        #expect(tests.first?.title == "Value")
        index.map = map(boxes: 1)
        #expect(SelfTest.all(in: file, index) { _ in false }.isEmpty)
    }

    @Test func coversAndWrittenDerivationsOfASlideAreFound() {
        let file = SubjectFile(url: subject.url.appending(path: "Slides.pdf"), folder: "")
        let written = Derivation(id: UUID(), title: "Log trick", page: 4, rect: .zero, created: .now)
        let empty = Derivation(id: UUID(), title: "Not begun", page: 1, rect: .zero, created: .now)
        let covers = [7, 2, 7].map { Cover(id: UUID(), page: $0, rect: CGRect(x: 0, y: 0, width: 9, height: 9)) }
        let tests = SelfTest.all(in: file, WritingIndex(derivations: [empty, written], covers: covers)) { $0 == written.id }
        #expect(tests.map(\.kind) == [.covers(3, page: 2), .derivation(written)])
        #expect(tests.map(\.title) == ["Slides", "Log trick"])
        #expect(Set(tests.map(\.id)).count == 2)
    }

    @Test func aTestOpensWithEverythingHidden() throws {
        let file = try files.createMap("Value", in: subject) { $0 = map(boxes: 2) }
        let model = DocumentModel(file: file, folder: files.writing(on: file, of: subject))
        model.start(SelfTest(file: file, kind: .map(boxes: 2)))
        #expect(model.mode == .test)
        #expect(model.map?.test?.asked.count == 2)
        #expect(model.map?.test?.opened == 0)
    }

    @Test func aDerivationWaitsForItsSteps() throws {
        let file = try files.createNotebook("Notes", in: subject)
        let model = DocumentModel(file: file, folder: files.writing(on: file, of: subject))
        let derivation = Derivation(id: UUID(), title: "", page: 0, rect: .zero, created: .now)
        model.start(SelfTest(file: file, kind: .derivation(derivation)))
        #expect(model.openDerivation?.id == derivation.id)
        #expect(model.testedDerivation == derivation.id)
    }

    /// With the keyboard of the system, every menu over a map that was tapped
    /// would bring it up.
    @Test func aMapThatWasTappedNeedsNoKeyboard() throws {
        let file = try files.createMap("Value", in: subject) { _ in }
        let model = DocumentModel(file: file, folder: files.writing(on: file, of: subject))
        let view = MapView(model: model, map: try #require(model.map))
        #expect(view.inputView != nil)
        #expect(view.inputAssistantItem.leadingBarButtonGroups.isEmpty)
    }
}
