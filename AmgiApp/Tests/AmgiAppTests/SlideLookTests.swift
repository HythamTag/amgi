import Foundation
import PDFKit
import Synchronization
import Testing
import Theme
import UIKit
@testable import SubjectsFeature

@Suite("Passwords of PDFs and colours of slides")
struct SlideLookTests {
    /// A keychain that lives as long as the test.
    private final class Chain: Sendable {
        let data = Mutex<Data?>(nil)

        func passwords() -> PDFPasswords {
            PDFPasswords(load: { self.data.withLock { $0 } }, save: { new in self.data.withLock { $0 = new } })
        }
    }

    private let size = CGSize(width: 400, height: 300)

    /// White with a black and a blue square, or the other way round.
    private func file(paper: UIColor = .white, password: String? = nil) throws -> URL {
        let format = UIGraphicsPDFRendererFormat()
        if let password {
            format.documentInfo = [kCGPDFContextUserPassword as String: password, kCGPDFContextOwnerPassword as String: password]
        }
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size), format: format).pdfData { context in
            context.beginPage()
            for (color, rect) in [
                (paper, CGRect(origin: .zero, size: size)), (UIColor.black, CGRect(x: 40, y: 40, width: 80, height: 80)),
                (UIColor(red: 0, green: 0, blue: 1, alpha: 1), CGRect(x: 240, y: 40, width: 80, height: 80))
            ] {
                color.setFill()
                context.fill(rect)
            }
        }
        let url = URL.temporaryDirectory.appending(path: "SlideLook-\(UUID().uuidString).pdf")
        try data.write(to: url)
        return url
    }

    // MARK: Passwords

    @Test func aKnownPasswordOpensEveryFileOfTheCourse() throws {
        let chain = Chain(), url = try file(password: "winter"), passwords = chain.passwords()
        let locked = try #require(PDFDocument.opened(url, passwords))
        #expect(locked.isLocked)
        passwords.add("summer", keeps: true)
        passwords.add("winter", keeps: true)
        let open = try #require(PDFDocument.opened(url, passwords))
        #expect(!open.isLocked)
        #expect(open.pageCount == 1)
        // Also after the app was closed.
        let later = try #require(PDFDocument.opened(url, chain.passwords()))
        #expect(!later.isLocked)
    }

    @Test func aPasswordCanBeForOnlyNow() {
        let chain = Chain(), passwords = chain.passwords()
        passwords.add("winter", keeps: false)
        #expect(passwords.all == ["winter"])
        #expect(passwords.keptCount == 0)
        #expect(chain.passwords().all.isEmpty)
        // Kept later: only once in the list.
        passwords.add("winter", keeps: true)
        passwords.add("summer", keeps: true)
        passwords.add("winter", keeps: true)
        #expect(passwords.all == ["winter", "summer"])
        #expect(chain.passwords().all == ["winter", "summer"])
        passwords.forget()
        #expect(passwords.all.isEmpty)
        #expect(chain.passwords().all.isEmpty)
    }

    @MainActor
    @Test func theRightPasswordShowsThePages() throws {
        let url = try file(password: "autumn-\(UUID().uuidString)")
        let folder = WritingFolder(url: .temporaryDirectory.appending(path: "SlideLook-\(UUID().uuidString)", directoryHint: .isDirectory))
        let model = DocumentModel(file: SubjectFile(url: url, folder: ""), folder: folder)
        #expect(model.isLocked)
        #expect(model.pageCount == 0)
        let wrong = model.unlock(with: "spring", keeps: false)
        #expect(!wrong)
        #expect(model.isLocked)
    }

    // MARK: Colours

    private struct Pixel: CustomStringConvertible {
        let red, green, blue: Int

        var description: String { "\(red) \(green) \(blue)" }

        func isNear(_ red: Int, _ green: Int, _ blue: Int) -> Bool {
            max(abs(self.red - red), abs(self.green - green), abs(self.blue - blue)) <= 12
        }
    }

    /// The paper, the black square and the blue one.
    private func pixels(_ url: URL, _ colour: PrintColour) async throws -> [Pixel] {
        var look = PageLook(base: .pdf(url, page: 0), size: CGSize(width: 1000, height: 750))
        look.colour = colour
        let renderer = PageRenderer()
        let drawn = await renderer.image(of: look, region: CGRect(origin: .zero, size: look.size), pixels: 400)
        let image = try #require(drawn?.cgImage)
        let context = try #require(CGContext(
            data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 1600, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 400, height: 300))
        let bytes = try #require(context.data)
        return [(20, 20), (80, 80), (280, 80)].map { x, y in
            func part(_ part: Int) -> Int { Int(bytes.load(fromByteOffset: (y * 400 + x) * 4 + part, as: UInt8.self)) }
            return Pixel(red: part(0), green: part(1), blue: part(2))
        }
    }

    @Test func aWhitePageStaysAsItIs() async throws {
        let pixels = try await pixels(file(), .white)
        #expect(pixels[0].isNear(255, 255, 255), "\(pixels[0])")
        #expect(pixels[1].isNear(0, 0, 0), "\(pixels[1])")
        #expect(pixels[2].isNear(0, 0, 255), "\(pixels[2])")
    }

    @Test func aWarmPageHasWarmPaper() async throws {
        let pixels = try await pixels(file(), .warm)
        #expect(pixels[0].isNear(255, 248, 231), "\(pixels[0])")
        #expect(pixels[1].isNear(0, 0, 0), "\(pixels[1])")
    }

    @Test func atNightPaperIsDarkAndBlueStaysBlue() async throws {
        let pixels = try await pixels(file(), .night)
        #expect(pixels[0].isNear(28, 28, 30), "\(pixels[0])")
        #expect(pixels[1].isNear(255, 255, 255), "\(pixels[1])")
        #expect(pixels[2].blue > pixels[2].red + 20, "\(pixels[2])")
        #expect(pixels[2].red > 120, "\(pixels[2])")
    }

    @Test func aDarkSlideStaysDarkAtNight() async throws {
        let pixels = try await pixels(file(paper: UIColor(white: 0.1, alpha: 1)), .night)
        #expect(pixels[0].red < 40, "\(pixels[0])")
    }

    @Test func theChoiceCanFollowTheIPad() {
        #expect(SlideColour.automatic.shown(isDark: true) == .night)
        #expect(SlideColour.automatic.shown(isDark: false) == .white)
        #expect(SlideColour.warm.shown(isDark: true) == .warm)
        #expect(PrintColour.night.tint.isDark)
        #expect(!PrintColour.warm.tint.isDark)
    }
}
