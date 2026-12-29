//
//  ImportHelper.swift
//  AppShared
//
//  Created by Vladimir Gusev on 30.03.2026.
//

import AnkiBackend
public import AnkiKit
import AnkiServices
import Dependencies
public import Foundation
import Theme

public enum ImportHelper {
    public static func importPackage(from url: URL) async throws -> String {
        // False only means that the app may read the file anyway, as with one
        // in its own folder.
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }

        // The engine needs a path of its own: a file from iCloud or another
        // app can move while it is read.
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tempFile = folder.appending(path: url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: tempFile)

        @Dependency(\.importExportService) var importExportService
        let path = tempFile.path(percentEncoded: false)
        // A whole collection brings its dates and answers with it. Without
        // them, every card would start from zero.
        let isCollection = url.pathExtension.lowercased() == "colpkg"
        return try await backendOffload {
            isCollection ? try importExportService.importApkgForMerge(path) : try importExportService.importAnkiPackage(path)
        }
    }

    /// Exports a single deck as an `.apkg` file in the temporary directory and
    /// returns the URL. The default options preserve scheduling, deck configs,
    /// and media — matching upstream Anki's "Export including media" preset.
    public static func exportDeck(
        deckId: DeckID,
        deckName: String,
        withScheduling: Bool = true,
        withDeckConfigs: Bool = true,
        withMedia: Bool = true
    ) throws -> URL {
        let safeName = deckName
            .replacingOccurrences(of: "::", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        let filename = "\(safeName).apkg"
        let tempDir = FileManager.default.temporaryDirectory
        let outPath = tempDir.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: outPath)

        @Dependency(\.importExportService) var importExportService
        _ = try importExportService.exportDeckPackage(
            deckId,
            outPath.path,
            withScheduling,
            withDeckConfigs,
            withMedia,
            false  // legacy
        )

        return outPath
    }
}
