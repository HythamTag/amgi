import AnkiBackend
import AnkiProtoBridge
@testable import AnkiServices
import Dependencies
import Foundation
import Testing

/// The engine makes no backup when no card changed since the last one. Someone
/// who asks for one, or goes back to an old one, still has to get it.
@Suite struct BackupTwiceTests {
    @Test func aSecondBackupIsThereAlthoughNothingChanged() async throws {
        try await withScratchCollection("backup-twice") { backend, dir in
            try withDependencies {
                $0.ankiBackend = backend
            } operation: {
                let service = ImportExportService.liveValue
                for name in ["one", "two", "three"] {
                    let folder = dir.appendingPathComponent(name)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try service.backUpCards(folder.path)
                    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                    #expect(files.count == 1 && files.allSatisfy { $0.hasSuffix(".colpkg") }, "\(name): \(files)")
                }
                // The cards are open again.
                #expect(try !backend.invoke(.deckNames).isEmpty)
            }
        }
    }
}
