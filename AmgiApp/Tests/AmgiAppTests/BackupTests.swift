import Foundation
import Testing
@testable import SubjectsFeature

@Suite("Backups")
struct BackupTests {
    private let place = URL.temporaryDirectory.appending(path: "backups-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var subjects: URL { place.appending(path: "Subjects") }
    private var cards: URL { place.appending(path: "Cards") }
    private var backups: Backups { Backups(root: place.appending(path: Backups.folderName)) }
    private var source: Backups.Source { Backups.Source(subjects: subjects, cards: cards) }

    private func write(_ text: String, _ path: String) throws {
        let url = place.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func read(_ path: String) -> String? { try? String(contentsOf: place.appending(path: path), encoding: .utf8) }

    private func fill() throws {
        try write("slides", "Subjects/RL/Lectures/01.pdf")
        try write("film", "Subjects/RL/Lectures/01.mp4")
        try write("ink", "Subjects/RL/Amgi Writing/Lectures/01/page-1.ink")
        try write("map", "Subjects/RL/Notebooks/Bellman.amgimap/index.json")
        try write("blue", "Subjects/RL/subject.json")
        try write("gone", "Subjects/.Trash/x/page-1.ink")
        try write("picture", "Cards/media/a.png")
        try write("answer", "Cards/answers/7/1-1.ink")
    }

    private func keep(_ folder: URL) throws { try Data("cards".utf8).write(to: folder.appending(path: "backup-1.colpkg")) }

    private func day(_ number: Double, hour: Double = 12) -> Date {
        Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000)).addingTimeInterval(number * 86_400 + hour * 3600)
    }

    @Test func whatWasWrittenIsInIt() throws {
        try fill()
        let backup = try backups.make(from: source, now: day(0), keepCards: keep)
        var there: [String] = []
        StorageUse.each(in: backup.url) { path, _ in there.append(path.joined(separator: "/")) }
        #expect(there.sorted() == [
            "Answers/7/1-1.ink", "Cards/backup-1.colpkg", "Folders/RL/Amgi Writing/Lectures/01/page-1.ink",
            "Folders/RL/Notebooks/Bellman.amgimap/index.json", "Folders/RL/subject.json",
        ])
        // The pictures of the cards are there once for all backups.
        #expect(read("Backups/Pictures/a.png") == "picture")
        #expect(backups.all().map(\.date) == [day(0)])
        #expect(!backups.isDue(day(0, hour: 23)))
        #expect(backups.isDue(day(1, hour: 1)))
    }

    @Test func halfABackupIsNone() throws {
        try fill()
        #expect(throws: CocoaError.self) { try backups.make(from: source, now: day(0)) { _ in throw CocoaError(.fileWriteOutOfSpace) } }
        #expect(throws: CocoaError.self) { try backups.make(from: source, now: day(0)) { _ in } }
        #expect(backups.all().isEmpty && backups.isDue(day(0)))
        // Nor is one that was still on its way when the app was closed.
        try write("ink", "Backups/2027-01-15 12.00.00/Folders/RL/page.ink")
        #expect(backups.all().isEmpty)
    }

    @Test func twoInOneSecondAreTwo() throws {
        try fill()
        let first = try backups.make(from: source, now: day(0), keepCards: keep)
        let second = try backups.make(from: source, now: day(0), keepCards: keep)
        #expect(first.url != second.url)
        #expect(backups.all().map(\.date) == [second.date, first.date])
        // One that goes wrong takes only itself away.
        #expect(throws: CocoaError.self) { try backups.make(from: source, now: day(0)) { _ in throw CocoaError(.fileWriteOutOfSpace) } }
        #expect(backups.all().map(\.date) == [second.date, first.date])
    }

    @Test func goingBackKeepsWhatCameLater() throws {
        try fill()
        let backup = try backups.make(from: source, now: day(0), keepCards: keep)
        try write("other ink", "Subjects/RL/Amgi Writing/Lectures/01/page-1.ink")
        try write("later", "Subjects/RL/Notebooks/New.amginotebook/index.json")
        try FileManager.default.removeItem(at: subjects.appending(path: "RL/Notebooks/Bellman.amgimap"))
        try FileManager.default.removeItem(at: cards)
        // The backup did not change with the file that it came from.
        try Backups.putBackWriting(of: backup, to: subjects)
        #expect(read("Subjects/RL/Amgi Writing/Lectures/01/page-1.ink") == "ink")
        #expect(read("Subjects/RL/Notebooks/Bellman.amgimap/index.json") == "map")
        #expect(read("Subjects/RL/Notebooks/New.amginotebook/index.json") == "later")
        #expect(read("Subjects/RL/Lectures/01.pdf") == "slides")
        try backups.putBackPictures(of: backup, to: cards)
        #expect(read("Cards/media/a.png") == "picture" && read("Cards/answers/7/1-1.ink") == "answer")
    }

    @Test func oneADayStaysForAWeek() throws {
        try fill()
        for number in 0..<9 { try backups.make(from: source, now: day(Double(number)), keepCards: keep) }
        try backups.make(from: source, now: day(5, hour: 20), keepCards: keep)
        try backups.make(from: source, now: day(8, hour: 14), keepCards: keep)
        backups.thin(now: day(8, hour: 15))
        #expect(backups.all().map(\.date) == [
            day(8, hour: 14), day(8), day(7), day(6), day(5, hour: 20), day(4), day(3), day(2),
        ])
        // One that someone goes back to must not go away under their hands.
        let oldest = try #require(backups.all().last)
        try backups.make(from: source, now: day(9), keepCards: keep)
        backups.thin(except: oldest, now: day(9))
        #expect(backups.all().contains(oldest))
        #expect(!backups.all().map(\.date).contains(day(8)))
    }

    @Test func anotherPlaceGetsTheNewestAndKeepsWhatIsNotOurs() throws {
        try fill()
        let outside = Backups(root: place.appending(path: "Cloud/\(Backups.outsideName)"))
        // From an app that was deleted.
        let old = try outside.make(from: source, now: day(0), keepCards: keep)
        var own: Set<String> = []
        for number in 1...4 {
            let new = try backups.make(from: source, now: day(Double(number)), keepCards: keep)
            try outside.take(new, from: backups)
            own.insert(new.url.lastPathComponent)
            outside.thin(days: 2, among: own, now: day(Double(number)))
        }
        #expect(outside.all().map(\.date) == [day(4), day(3), day(0)])
        #expect(outside.all().last?.date == old.date)
        #expect(read("Cloud/Amgi Backups/Pictures/a.png") == "picture")

        // And from there into a new app.
        let new = Backups(root: place.appending(path: "New/Backups"))
        try new.take(try #require(outside.all().first), from: outside)
        #expect(new.all().map(\.date) == [day(4)])
        try Backups.putBackWriting(of: try #require(new.all().first), to: place.appending(path: "New/Subjects"))
        #expect(read("New/Subjects/RL/Amgi Writing/Lectures/01/page-1.ink") == "ink")
        #expect(read("New/Backups/Pictures/a.png") == "picture")
    }
}
