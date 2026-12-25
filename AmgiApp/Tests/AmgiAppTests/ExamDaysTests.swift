import AnkiKit
import Foundation
import Testing
@testable import SubjectsFeature

@Suite("The days around an exam, and what takes space")
struct ExamDaysTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func folder(_ name: String, _ hours: Double, last: Bool = false, away: Bool = false) -> (subject: Subject, settings: SubjectSettings) {
        var settings = SubjectSettings()
        settings.examDate = now.addingTimeInterval(hours * 3600)
        if last { settings.lastExam = settings.examDate }
        if away { settings.putAway = now }
        return (Subject(url: URL(filePath: "/tmp/\(name)", directoryHint: .isDirectory)), settings)
    }

    @Test func onlyNearExamsAndThoseJustOver() {
        let noon = calendar.startOfDay(for: now).addingTimeInterval(12 * 3600).timeIntervalSince(now) / 3600
        let folders = [
            folder("Far", noon + 72), folder("Tomorrow", noon + 24), folder("Over", noon - 48), folder("Long over", noon - 24 * 40),
            folder("Answered", noon - 24, last: true), folder("Away", noon + 24, away: true)
        ]
        let moments = ExamMoment.all(folders, now: now, calendar: calendar)
        #expect(moments.map(\.id) == ["near Tomorrow", "over Over"])
        guard case .near(_, _, let isToday)? = moments.first else {
            Issue.record("No exam is near")
            return
        }
        #expect(!isToday)
    }

    @Test func anExamThatIsMinutesAwayIsToday() {
        let moments = ExamMoment.all([folder("Soon", 0.01)], now: now, calendar: calendar)
        #expect(moments.first?.id == "near Soon")
        #expect(ExamMoment.all([folder("Just over", -0.01)], now: now, calendar: calendar).first?.id == "over Just over")
    }

    // MARK: Space

    @Test func everyFileIsCountedWhereItBelongs() {
        #expect(StorageUse.kind(of: ["RL", "Lectures", "01.pdf"]) == .slides)
        #expect(StorageUse.kind(of: ["RL", "Lectures", "01.MP4"]) == .videos)
        #expect(StorageUse.kind(of: ["RL", "Amgi Writing", "Lectures", "01.pdf", "page-1.ink"]) == .writing)
        #expect(StorageUse.kind(of: ["RL", "Notebooks", "Proofs.amginotebook", "index.json"]) == .writing)
        #expect(StorageUse.kind(of: ["RL", "Old Versions", "01.pdf"]) == .oldVersions)
        #expect(StorageUse.kind(of: ["RL", "Amgi Writing", "Old Versions", "01.pdf", "page-1.ink"]) == .oldVersions)
        #expect(StorageUse.kind(of: [".Trash", "A", "video.mp4"]) == .trash)
        #expect(StorageUse.kind(of: ["plan.json"]) == .slides)
    }

    @Test func theSpaceIsMeasured() async throws {
        let root = URL.temporaryDirectory.appending(path: "Space-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ path: String, _ size: Int) throws {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 1, count: size).write(to: url)
        }
        try write("Subjects/RL/Lectures/01.pdf", 300)
        try write("Subjects/RL/Lectures/01.mp4", 5000)
        try write("Subjects/RL/Lectures/02.mov", 7000)
        try write("Subjects/.Trash/X/old.pdf", 40)
        try write("Cards/default/collection.anki2", 900)
        try write("Documents/Backups for Me/a.colpkg", 60)
        try write("Documents/Other/b.txt", 1000)
        let subjects = root.appending(path: "Subjects", directoryHint: .isDirectory)
        let use = await StorageUse.measured(
            subjects: subjects, cards: root.appending(path: "Cards", directoryHint: .isDirectory),
            documents: root.appending(path: "Documents", directoryHint: .isDirectory)
        )
        #expect(use.bytes == [.slides: 300, .videos: 12_000, .trash: 40, .cards: 900, .backups: 60])
        #expect(use.total == 13_300)
        let videos = await LargeFile.videos(in: subjects)
        #expect(videos.map(\.name) == ["02", "01"])
        #expect(videos.map(\.folder) == ["RL", "RL"])
        #expect(videos.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })
    }

    @Test func theCardsOfAPutAwayFolderAreRemembered() throws {
        let files = SubjectFiles(root: .temporaryDirectory.appending(path: "Away-\(UUID().uuidString)", directoryHint: .isDirectory))
        defer { try? FileManager.default.removeItem(at: files.root) }
        let subject = try files.create("Robotics")
        #expect(files.loadPutAway(of: subject).isEmpty)
        try files.savePutAway([CardID(3), CardID(1)], of: subject)
        #expect(files.loadPutAway(of: subject) == [CardID(3), CardID(1)])
        #expect(files.contents(of: subject).all.isEmpty)
    }
}
