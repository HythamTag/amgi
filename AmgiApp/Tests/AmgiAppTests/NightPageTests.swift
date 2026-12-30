import CoreGraphics
import Foundation
import PDFKit
import SwiftUI
import Testing
import Theme
import UIKit
@testable import AppShared
@testable import SubjectsFeature

/// Dark pages with light words, and photos that stay photos.
@Suite("Pages at night", .serialized)
@MainActor
final class NightPageTests {
    private let root = URL.temporaryDirectory.appending(path: "NightPageTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let store: FolderStore
    private let subject: Subject

    init() throws {
        let files = SubjectFiles(root: root)
        store = FolderStore(files: files, recent: RecentFiles(defaults: try #require(UserDefaults(suiteName: "NightPageTests.\(UUID())"))))
        subject = try files.create("RL")
        store.load()
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    // MARK: Pictures

    private func picture(_ size: CGSize = CGSize(width: 200, height: 100), isClear: Bool = false, _ draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = !isClear
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            if !isClear {
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            draw(context.cgContext)
        }
    }

    /// Black signs, as an equation has them.
    private func equation(isClear: Bool) -> UIImage {
        picture(isClear: isClear) { context in
            context.setFillColor(UIColor.black.cgColor)
            for column in 0..<8 { context.fill(CGRect(x: 14 + column * 22, y: 30, width: 8, height: 40)) }
        }
    }

    /// Something else in every place, up to the edges.
    private var photo: UIImage {
        picture { context in
            for row in 0..<20 {
                for column in 0..<40 {
                    context.setFillColor(red: CGFloat(column) / 40, green: 0.4 + CGFloat(row) / 40, blue: CGFloat((column * 7 + row * 3) % 20) / 20, alpha: 1)
                    context.fill(CGRect(x: column * 5, y: row * 5, width: 5, height: 5))
                }
            }
        }
    }

    private func stays(_ image: UIImage) throws -> Bool {
        let image = try #require(image.cgImage)
        return try #require(PictureColours(image, width: 160)).staysAtNight()
    }

    @Test func wordsTurnAndPhotosStay() throws {
        let clear = try stays(equation(isClear: true)), white = try stays(equation(isClear: false)), photo = try stays(photo)
        #expect(!clear, "black signs on nothing at all can't be seen at night")
        #expect(!white)
        #expect(photo)
        // Dark already, such as a game or a black board.
        let dark = try stays(picture { context in
            context.setFillColor(red: 0.1, green: 0.1, blue: 0.2, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        })
        #expect(dark)
    }

    /// Handed out exams are often scans: grey paper, darker at one side.
    @Test func aScannedPageTurnsButAPhotoOfThePageSizeStays() throws {
        let scan = picture { context in
            for row in 0..<20 {
                for column in 0..<40 {
                    let grey = 0.72 + CGFloat(column) / 200 + CGFloat((column * 7 + row * 3) % 5) / 100
                    context.setFillColor(red: grey, green: grey * 0.98, blue: grey * 0.94, alpha: 1)
                    context.fill(CGRect(x: column * 5, y: row * 5, width: 5, height: 5))
                }
            }
            context.setFillColor(UIColor.black.cgColor)
            for line in 0..<6 { context.fill(CGRect(x: 20, y: 10 + line * 15, width: 150, height: 3)) }
        }
        let page = CGRect(x: 0, y: 0, width: 1, height: 1)
        let grey = try #require(scan.cgImage), many = try #require(photo.cgImage)
        let paper = try #require(PictureColours(grey, width: 160)), other = try #require(PictureColours(many, width: 160))
        #expect(!paper.staysAtNight(in: page, fillsPage: true))
        #expect(other.staysAtNight(in: page, fillsPage: true))
    }

    private func pdf(_ draw: (CGContext) -> Void) throws -> URL {
        let url = root.appending(path: "\(UUID().uuidString).pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 300)).pdfData { context in
            context.beginPage()
            draw(context.cgContext)
        }.write(to: url)
        return url
    }

    private struct Pixels {
        let bytes: [UInt8]

        /// On a page of 400 by 300.
        func at(_ x: Int, _ y: Int) -> [Int] { (0..<3).map { Int(bytes[(y * 400 + x) * 4 + $0]) } }
    }

    private func drawn(_ look: PageLook) async throws -> Pixels {
        let image = await PageRenderer().image(of: look, region: CGRect(origin: .zero, size: look.size), pixels: 400)
        return try pixels(try #require(image))
    }

    private func pixels(_ image: UIImage) throws -> Pixels {
        let image = try #require(image.cgImage)
        let context = try #require(CGContext(
            data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 1600, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 400, height: 300))
        let data = try #require(context.data)
        return Pixels(bytes: [UInt8](UnsafeRawBufferPointer(start: data, count: 480_000)))
    }

    private func isNear(_ colour: [Int], _ other: [Int], _ most: Int = 14) -> Bool { zip(colour, other).allSatisfy { abs($0 - $1) <= most } }

    @Test func aPageSaysWhereItsPicturesAre() throws {
        let url = try pdf { _ in
            photo.draw(in: CGRect(x: 40, y: 30, width: 200, height: 100))
            equation(isClear: true).draw(in: CGRect(x: 100, y: 200, width: 100, height: 50))
        }
        let page = try #require(PDFDocument(url: url)?.page(at: 0)?.pageRef)
        let places = PagePictures.places(on: page)
        for place in [CGRect(x: 0.1, y: 0.1, width: 0.5, height: 1.0 / 3), CGRect(x: 0.25, y: 2.0 / 3, width: 0.25, height: 1.0 / 6)] {
            let isFound = places.contains { found in
                [found.minX - place.minX, found.minY - place.minY, found.width - place.width, found.height - place.height].allSatisfy { abs($0) < 0.01 }
            }
            #expect(isFound, "\(place) in \(places)")
        }
    }

    @Test func onAPageAtNightOnlyThePhotoStays() async throws {
        let url = try pdf { _ in
            photo.draw(in: CGRect(x: 40, y: 30, width: 200, height: 100))
            equation(isClear: true).draw(in: CGRect(x: 40, y: 180, width: 200, height: 100))
        }
        var look = PageLook(base: .pdf(url, page: 0), size: CGSize(width: 1000, height: 750))
        let day = try await drawn(look)
        look.colour = .night
        let night = try await drawn(look)
        let paper = night.at(320, 150), sign = night.at(40 + 18, 180 + 50)
        #expect(isNear(paper, [30, 30, 30]), "\(paper)")
        #expect(isNear(sign, [227, 227, 227]), "\(sign)")
        for (x, y) in [(62, 52), (142, 82), (222, 112)] {
            let was = day.at(x, y), now = night.at(x, y)
            #expect(isNear(now, was.map { $0 * 82 / 100 }), "\(was) and \(now)")
        }
    }

    @Test func thePageItselfIsNeverChanged() async throws {
        let url = try pdf { _ in photo.draw(in: CGRect(x: 40, y: 30, width: 200, height: 100)) }, before = try Data(contentsOf: url)
        var look = PageLook(base: .pdf(url, page: 0), size: CGSize(width: 1000, height: 750))
        look.colour = .night
        _ = try await drawn(look)
        let after = try Data(contentsOf: url)
        #expect(after == before)
    }

    // MARK: Own pages

    @Test func ownPaperTurnsToo() {
        #expect(PrintColour.night.shown(.white) == .night)
        #expect(PrintColour.night.shown(.cream) == .night)
        #expect(PrintColour.night.shown(.black) == .night)
        #expect(PrintColour.warm.shown(.white) == .cream)
        // A dark colour that someone chose stays that colour.
        let green = PaperTint(hex: "1F3A2E")
        #expect(PrintColour.night.shown(green) == green)
        #expect(PrintColour.warm.shown(green) == green)
        #expect(PrintColour.white.shown(green) == green)
    }

    @Test func aPictureOnAPageIsTurnedAndKept() throws {
        let words = try pixels(NightArtist.picture(equation(isClear: true))), same = try pixels(NightArtist.picture(photo))
        // 200 by 100 on 400 by 300.
        #expect(isNear(words.at(10, 10), [30, 30, 30]), "\(words.at(10, 10))")
        #expect(isNear(words.at(36, 150), [227, 227, 227]), "\(words.at(36, 150))")
        let was = try pixels(photo).at(205, 150), now = same.at(205, 150)
        #expect(isNear(now, was.map { $0 * 82 / 100 }), "\(was) and \(now)")
    }

    // MARK: The choice

    @Test func oneDocumentCanHaveItsOwn() throws {
        let file = try store.files.createNotebook("Notes", in: subject), other = try store.files.createNotebook("Others", in: subject)
        let model = try store.open(file, of: subject)
        #expect(model.ownColour == nil)
        model.setOwnColour(.night)
        #expect(model.colour == .night)
        #expect(model.look(of: 0).tint == .night)
        #expect(model.pageScheme == .dark)
        // What leaves the app is as it was.
        #expect(model.fullLook(of: 0).tint == .white)
        model.save()
        let again = try store.open(file, of: subject), beside = try store.open(other, of: subject)
        #expect(again.ownColour == .night)
        #expect(beside.ownColour == nil)
        model.setOwnColour(nil)
        #expect(model.ownColour == nil)
    }

    @Test func aMapFollowsItsPaper() throws {
        let file = try store.files.createMap("Values", in: subject) { _ in }
        let model = try store.open(file, of: subject), map = try #require(model.map)
        #expect(!map.artist.ink.isNight)
        model.setOwnColour(.night)
        #expect(map.artist.ink.isNight)
        let areAllDark = map.artist.boxes.values.allSatisfy { $0.look.ink.isNight }
        #expect(areAllDark)
        model.setOwnColour(.white)
        #expect(!map.artist.ink.isNight)
    }

    /// An index that a later version of the app wrote must still open.
    @Test func anUnknownColourIsNoReasonToLoseTheWriting() throws {
        var index = WritingIndex()
        index.colour = .warm
        let text = try #require(String(data: try JSONEncoder().encode(index), encoding: .utf8))
        let read = try JSONDecoder().decode(WritingIndex.self, from: Data(text.utf8))
        #expect(read.colour == .warm)
        #expect(text.contains("warm"))
        let later = try JSONDecoder().decode(WritingIndex.self, from: Data(text.replacingOccurrences(of: "warm", with: "violet").utf8))
        #expect(later.colour == nil)
    }
}
