import Foundation
import Testing
import UIKit
@testable import SubjectsFeature

/// PDFs that come from another app, and where they go.
@MainActor
@Suite("Shared files", .serialized)
final class SharedFilesTests {
    private let url = URL.temporaryDirectory.appending(path: "SharedFilesTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let files: SubjectFiles

    init() throws {
        files = SubjectFiles(root: url.appending(path: "Subjects", directoryHint: .isDirectory))
        _ = try files.subjects()
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    private func pdf(_ name: String, _ text: String = "A page", in folder: String = "Other App") throws -> URL {
        let parent = url.appending(path: folder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let target = parent.appending(path: "\(name).pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 960, height: 540)).writePDF(to: target) { context in
            context.beginPage()
            text.draw(at: CGPoint(x: 96, y: 200), withAttributes: [.font: UIFont.systemFont(ofSize: 30)])
        }
        return target
    }

    private func file(_ name: String, _ folder: String) -> SubjectFile {
        SubjectFile(url: URL(filePath: "/RL/\(folder)/\(name).pdf"), folder: folder)
    }

    // MARK: Its place

    @Test(arguments: [
        // A lecture goes to the lectures, what is to solve does not.
        ("Lecture 9", "Lectures"), ("RL_2026_L09", "Lectures"), ("Exercise 4", ""), ("Mock Exam 2", ""), ("Exam 3 Solution", ""),
        // A newer version goes where the old one is.
        ("Lecture 8 (updated)", "Lectures"), ("Sheet 1 v2", "Worksheets"),
    ])
    func aPDFGoesWhereItBelongs(name: String, place: String) {
        let there = [file("Lecture 7", "Lectures"), file("Lecture 8", "Lectures"), file("Sheet 1", "Worksheets"), file("Formulas", "")]
        #expect(SubjectFiles.place(for: name, among: there) == place)
    }

    @Test func withoutOneFolderOfLecturesItStaysAtTheTop() {
        #expect(SubjectFiles.place(for: "Lecture 9", among: []).isEmpty)
        #expect(SubjectFiles.place(for: "Lecture 9", among: [file("Exam 1", "Exams")]).isEmpty)
        #expect(SubjectFiles.place(for: "Lecture 9", among: [file("a", "Lectures/1"), file("b", "Lectures/2")]).isEmpty)
        // Questions and solutions have the same names.
        #expect(SubjectFiles.place(for: "Exercise 1", among: [file("Exercise 1", "Questions"), file("Exercise 1", "Solutions")]).isEmpty)
    }

    @Test func aNewerVersionIsFoundInItsOwnPlace() throws {
        let subject = try files.create("RL")
        _ = try pdf("Lecture 8", "Old", in: "RL/Lectures")
        _ = try files.add(url.appending(path: "RL", directoryHint: .isDirectory), to: subject)
        let versions = try files.add(try pdf("Lecture 8 (updated)", "New"), to: subject)
        #expect(versions.map(\.old.id) == ["Lectures/Lecture 8.pdf"])
        #expect(versions.map(\.new.id) == ["Lectures/Lecture 8 (updated).pdf"])
    }

    // MARK: Sharing

    @Test func aSharedPDFWaitsForItsFolder() async throws {
        let shared = SharedFiles(), source = try pdf("Lecture 1"), subject = try files.create("RL")
        #expect(SharedFiles.fits(source) && !SharedFiles.fits(URL(filePath: "/Deck.apkg")))
        #expect(await shared.take(source))
        // The other app can take its file back.
        try FileManager.default.removeItem(at: source)
        let copy = try #require(shared.waiting.first)
        #expect(copy.lastPathComponent == "Lecture 1.pdf")

        let added = try shared.put(into: subject, of: files)
        #expect(added.only?.id == "/Lecture 1.pdf")
        #expect(files.contents(of: subject).documents.map(\.name) == ["Lecture 1"])
        #expect(shared.waiting.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: copy.path))
    }

    @Test func whatIsThereAlreadyOpensAndIsNotAddedAgain() async throws {
        let shared = SharedFiles(), source = try pdf("Lecture 1"), subject = try files.create("RL")
        for isNew in [true, false] {
            await shared.take(source)
            let added = try shared.put(into: subject, of: files)
            #expect(added.files.isEmpty == !isNew)
            #expect(added.only?.name == "Lecture 1")
        }
        #expect(files.contents(of: subject).documents.count == 1)
    }

    @Test func severalGoTogetherAndABadOneDoesNotStopThem() async throws {
        let shared = SharedFiles(), subject = try files.create("RL")
        let bad = url.appending(path: "Bad.pdf")
        try Data("not a PDF".utf8).write(to: bad)
        for one in [try pdf("Lecture 1"), bad, try pdf("Lecture 2")] { await shared.take(one) }
        #expect(shared.waiting.count == 3)
        let added = try shared.put(into: subject, of: files)
        #expect(added.files.map(\.name) == ["Lecture 1", "Lecture 2"])
        #expect(added.only == nil)

        await shared.take(bad)
        #expect(throws: SubjectFileError.self) { try shared.put(into: subject, of: files) }
        #expect(shared.waiting.isEmpty)
    }

    @Test func withoutAnAnswerNothingIsKept() async throws {
        let shared = SharedFiles(), source = try pdf("Lecture 1")
        await shared.take(source)
        let copy = try #require(shared.waiting.first)
        shared.drop()
        #expect(shared.waiting.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(await !shared.take(url.appending(path: "Nowhere.pdf")))
        #expect(shared.error != nil)
    }

    @Test func aDraggedPDFKeepsItsName() throws {
        let source = try pdf("tmp123")
        for name in ["Lecture 5", "Lecture 5.pdf"] {
            let copy = try SharedFiles.copy(source, name: SharedFiles.withoutEnding(name))
            #expect(copy.lastPathComponent == "Lecture 5.pdf")
            SharedFiles.remove(copy)
        }
    }
}
