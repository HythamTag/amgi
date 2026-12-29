import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import SubjectsFeature

@Suite("Long derivations in the boxes of a map")
@MainActor
struct MapDerivationTests {
    private let files: SubjectFiles
    private let subject: Subject
    private let file: SubjectFile
    private let box = MapBox(title: "Incremental Sample Mean")

    init() throws {
        files = SubjectFiles(root: URL.temporaryDirectory.appending(path: "maps-\(UUID().uuidString)", directoryHint: .isDirectory))
        subject = try files.create("Robots")
        let box = box
        file = try files.createMap("Mean", in: subject) { map in map.add(box, under: map.middle.id) }
    }

    private var folder: WritingFolder { files.writing(on: file, of: subject) }

    /// A photo of a whole page would hide the map around its box.
    @Test func aTallPictureDoesNotHideTheMap() {
        var photo = MapBoxLook(title: "Whiteboard")
        photo.parts = [MapPart(.picture(file: "picture.png", source: nil), size: CGSize(width: 900, height: 1800))]
        let tall = MapBoxDrawing(photo).size.size
        #expect(tall.height > 360 && tall.height < 440)
        #expect(tall.width < 250)
        photo.parts = [MapPart(.picture(file: "picture.png", source: nil), size: CGSize(width: 900, height: 300))]
        let wide = MapBoxDrawing(photo).size.size
        #expect(wide.width == 330)
        #expect(wide.height < 180)
    }

    private func document() -> DocumentModel { DocumentModel(file: file, folder: folder) }

    private func ink(height: CGFloat) -> PKDrawing {
        let ends = [CGPoint(x: 20, y: 20), CGPoint(x: 60, y: 20 + height)].map {
            PKStrokePoint(location: $0, timeOffset: 0, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        return PKDrawing(strokes: [
            PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: ends, creationDate: Date(timeIntervalSince1970: 0)))
        ])
    }

    @Test func thePaperOpensBesideTheMapAndTheBoxStaysSmall() throws {
        let model = document(), map = try #require(model.map)
        map.addDerivation(to: box.id, on: model)
        let open = try #require(model.openDerivation)
        #expect(model.isInBox(open))
        #expect(model.title(of: open) == "Incremental Sample Mean")
        let before = try #require(map.artist.boxes[box.id]?.size.size.height)
        model.record(ink(height: 2500), for: .derivation(open.id))
        model.closeDerivation()
        #expect(model.openDerivation == nil)
        #expect(map.artist.boxes[box.id]?.size.size.height == before)
        let part = try #require(map.map[box.id]?.parts.first)
        #expect(MapDerivation.pages(of: part.size) == 3)

        let again = document(), id = open.id
        #expect(again.index.map?.derivation(id)?.source == nil)
        #expect(again.drawing(for: .derivation(id)).strokes.count == 1)
    }

    @Test func itCanGetANameAndGo() throws {
        let model = document(), map = try #require(model.map)
        map.addDerivation(to: box.id, on: model)
        let open = try #require(model.openDerivation)
        model.rename(open, to: " Proof ")
        #expect(model.openDerivation?.title == "Proof")
        model.delete(open)
        #expect(model.openDerivation == nil)
        #expect(map.map[box.id]?.parts.isEmpty == true)
    }

    @Test func longWritingFolds() throws {
        let short = try MapPart(folding: ink(height: 200), in: folder)
        #expect(short.derivation == nil)
        let long = try MapPart(folding: ink(height: 1500), in: folder)
        let derivation = try #require(long.derivation)
        #expect(folder.ink(.derivation(derivation.id)) != nil)
        #expect(long.files == [InkKey.derivation(derivation.id).fileName])
    }

    /// The one beside a slide is not copied: the box only knows where it is.
    @Test func aDerivationBesideASlideStaysThere() throws {
        var source = PageItem.Source(subject: "Robots", file: "05.pdf", name: "05", page: 7, rect: .zero)
        source.derivation = UUID()
        let part = MapPart(.derivation(id: UUID(), title: "Proof", source: source))
        #expect(part.files.isEmpty)
        let data = try JSONEncoder().encode(part)
        let read = try JSONDecoder().decode(MapPart.self, from: data)
        #expect(read == part)
    }

    @Test func aBoxCanShowOnlyItsName() throws {
        let model = document(), map = try #require(model.map)
        #expect(map.artist.boxes[box.id]?.openerRect == nil)
        map.change { $0.change(box.id) { $0.parts = [MapPart(.words(TypedText(plain: "Without storing all past returns.")))] } }
        let open = try #require(map.artist.boxes[box.id])
        #expect(open.openerRect != nil)
        map.toggleContent(box.id)
        let closed = try #require(map.artist.boxes[box.id])
        #expect(closed.size.size.height < open.size.size.height)
        #expect(closed.look.isOpen == false)
        // A switch for the whole map counts for every box again.
        map.change { $0.setOnlyTitles(false) }
        #expect(map.artist.boxes[box.id]?.look.isOpen == true)
        map.undo()
        map.setTest(MapTest(of: map.map))
        #expect(map.artist.boxes[box.id]?.look.parts.count == 1)
    }

    @Test func thePageStandsBelowTheName() throws {
        let model = document(), map = try #require(model.map)
        let before = try #require(map.artist.boxes[box.id])
        #expect(before.page == nil)
        map.change { $0.change(box.id) { $0.slide = PageItem.Source(subject: "Robots", file: "05.pdf", name: "05", page: 7, rect: .zero) } }
        let drawing = try #require(map.artist.boxes[box.id])
        let page = try #require(drawing.page)
        #expect(drawing.look.numbers.page == "8")
        #expect(page.maxY < drawing.size.head)
        #expect(drawing.size.head > before.size.head)
    }
}
