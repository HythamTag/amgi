//
//  BackupKeeper.swift
//  SubjectsFeature
//

import AnkiBackend
import AnkiServices
import AppCore
import AppShared
import Dependencies
import Foundation
import Observation
import Theme
import UIKit

/// Backs up everything once a day, when the app goes to the background: then
/// nobody waits for it.
@Observable @MainActor
package final class BackupKeeper {
    package static let shared = BackupKeeper()

    enum Part { case writing, cards }

    /// The newest first.
    private(set) var all: [Backup] = []
    private(set) var isWorking = false
    /// What to say about it. Every page is made again when the cards are other
    /// ones, and a page would forget it.
    var done: String?
    /// The last one that was made by itself did not work.
    private(set) var problem: String?
    private(set) var folderName: String?
    private(set) var hasFolder = false
    /// Why the newest one is not in the folder outside.
    private(set) var folderProblem: String?

    private let backups: Backups
    private let outside = BackupFolder()
    private let source: @MainActor () -> Backups.Source
    @ObservationIgnored @Dependency(\.importExportService) private var engine

    init(backups: Backups = Backups(), source: @escaping @MainActor () -> Backups.Source = BackupKeeper.everything) {
        self.backups = backups
        self.source = source
    }

    private static func everything() -> Backups.Source {
        Backups.Source(subjects: SubjectFiles().root, cards: AccountStore.profileDirectory(for: AccountStore.shared.selectedID))
    }

    func load() async {
        let backups = backups, outside = outside
        (all, folderName, hasFolder) = await Self.away { (backups.all(), outside.name, outside.isChosen) }
    }

    // MARK: Making one

    /// Once a day, also while the screen is off.
    package func goesAway() {
        guard !isWorking, CollectionLifecycle.shared.current != nil, backups.isDue() else { return }
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = app.beginBackgroundTask(withName: "AmgiBackup") { app.endBackgroundTask(id) }
        Task {
            do {
                try await make()
                problem = nil
            } catch {
                problem = error.localizedDescription
            }
            app.endBackgroundTask(id)
        }
    }

    func makeNow() async throws {
        try await make()
        problem = nil
    }

    /// - Parameter kept: an old one that someone goes back to.
    private func make(except kept: Backup? = nil) async throws {
        guard !isWorking, let token = CollectionLifecycle.shared.current, CollectionLifecycle.shared.beginAccess(token) else { throw BackupError.busy }
        isWorking = true
        defer {
            CollectionLifecycle.shared.endAccess()
            isWorking = false
        }
        let backups = backups, source = source(), engine = engine
        let new = try await Self.away {
            let new = try backups.make(from: source) { try engine.backUpCards($0.path(percentEncoded: false)) }
            backups.thin(except: kept)
            return new
        }
        await copyOutside(new)
        await load()
    }

    /// The one in the app is there in any case.
    private func copyOutside(_ backup: Backup) async {
        guard outside.isChosen else { return folderProblem = nil }
        let backups = backups, outside = outside
        do {
            try await Self.away {
                try outside.use {
                    try $0.take(backup, from: backups)
                    outside.add(backup)
                    $0.thin(days: BackupFolder.days, among: outside.ownNames)
                }
            }
            folderProblem = nil
        } catch {
            folderProblem = error.localizedDescription
        }
    }

    // MARK: The folder outside

    func choose(_ folder: URL) async throws {
        try outside.choose(folder)
        if let newest = backups.all().first { await copyOutside(newest) } else { try await makeNow() }
        await load()
    }

    func forgetFolder() async {
        outside.forget()
        folderProblem = nil
        await load()
    }

    /// Of a folder that someone picked, such as after a new start.
    func others(in folder: URL) async throws -> [Backup] {
        let backups = backups
        // They come into the app first, so that they can be read at any time.
        return try await Self.away {
            try BackupFolder.use(folder) { other in
                let found = other.all()
                guard !found.isEmpty else { throw BackupError.none }
                for backup in found { try backups.take(backup, from: other) }
                return found
            }
        }
    }

    // MARK: Going back

    /// What is there now is backed up before, so this can be taken back too.
    func putBack(_ parts: Set<Part>, of backup: Backup, in store: FolderStore) async throws {
        try await make(except: backup)
        isWorking = true
        defer { isWorking = false }
        let backups = backups, source = source(), engine = engine
        if parts.contains(.writing) {
            try await Self.away { try Backups.putBackWriting(of: backup, to: source.subjects) }
            store.load()
        }
        if parts.contains(.cards), let cards = backup.cards {
            try await CollectionTransition.live.replaceCards {
                try await Self.away {
                    try engine.goBackToCards(cards.path(percentEncoded: false))
                    try backups.putBackPictures(of: backup, to: source.cards)
                }
            }
        }
    }

    func delete(_ backup: Backup) async throws {
        try backups.delete(backup)
        await load()
    }

    @concurrent
    private nonisolated static func away<Result: Sendable>(_ work: @Sendable () throws -> Result) async rethrows -> Result { try work() }
}

enum BackupError: LocalizedError {
    case none, busy

    var errorDescription: String? {
        switch self {
        case .none: L("There is no backup of this app in that folder.")
        case .busy: L("The app is busy with the cards right now. Try again in a moment.")
        }
    }
}
