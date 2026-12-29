//
//  SharedFiles.swift
//  SubjectsFeature
//

package import Foundation
import Observation
import UniformTypeIdentifiers

/// PDFs that another app gave to this one. They wait here until someone says
/// which folder they belong to.
@Observable @MainActor
package final class SharedFiles {
    package static let shared = SharedFiles()

    /// Own copies: the file of the other app can be gone by then.
    private(set) var waiting: [URL] = []
    var error: String?
    /// How many documents cover the screen. The one in front asks then.
    var documents = 0
    /// Knows the folders, also for a document that covers them.
    @ObservationIgnored weak var store: FolderStore?

    init() {}

    package nonisolated static func fits(_ url: URL) -> Bool { url.pathExtension.lowercased() == "pdf" }

    /// - Returns: whether it waits here now.
    @discardableResult
    package func take(_ url: URL) async -> Bool {
        do {
            waiting.append(try await Self.taken(url))
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// Puts all that wait into a folder.
    func put(into subject: Subject, of files: SubjectFiles) throws -> Added {
        let sources = waiting
        waiting = []
        defer { sources.forEach(Self.remove) }
        return try files.addAll(sources, to: subject)
    }

    /// They are not wanted any more. The originals stay where they are.
    func drop() {
        waiting.forEach(Self.remove)
        waiting = []
    }

    // MARK: Copies

    /// A file can still be in the cloud, so this can take a while.
    @concurrent
    private nonisolated static func taken(_ url: URL) async throws -> URL {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        var failure: NSError?, copy: Result<URL, any Error>?
        unsafe NSFileCoordinator().coordinate(readingItemAt: url, error: &failure) { there in copy = Result { try Self.copy(there) } }
        if let failure { throw failure }
        guard let made = try copy?.get() else { throw CocoaError(.fileReadUnknown) }
        // Such a file is only there for this app. Nobody would find it again.
        let inbox = URL.documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory)
        if url.deletingLastPathComponent().standardizedFileURL.path == inbox.standardizedFileURL.path {
            try? FileManager.default.removeItem(at: url)
        }
        return made
    }

    /// - Parameter name: another one than that of the file, without its ending.
    nonisolated static func copy(_ url: URL, name: String? = nil) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "Shared/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = name.flatMap(SubjectFiles.cleaned) ?? url.deletingPathExtension().lastPathComponent
        let copy = folder.appending(path: "\(name).pdf")
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }

    /// Each copy lies in a folder of its own.
    nonisolated static func remove(_ copy: URL) { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }

    /// What is dragged here from another app is only there for a moment.
    static func fetch(_ dragged: [NSItemProvider]) async -> [URL] {
        var copies: [URL] = []
        for provider in dragged {
            let name = provider.suggestedName
            let copy: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadFileRepresentation(forTypeIdentifier: UTType.pdf.identifier) { url, _ in
                    continuation.resume(returning: url.flatMap { try? Self.copy($0, name: name.map(Self.withoutEnding)) })
                }
            }
            if let copy { copies.append(copy) }
        }
        return copies
    }

    nonisolated static func withoutEnding(_ name: String) -> String {
        name.lowercased().hasSuffix(".pdf") ? String(name.dropLast(4)) : name
    }
}

/// What came into a folder.
struct Added: Equatable {
    var files: [SubjectFile] = []
    /// Those that were there already, so nothing was done.
    var known: [SubjectFile] = []
    /// Those that may take the place of a file that was there.
    var versions: [NewVersion] = []

    /// The one to open now, when there is only one.
    var only: SubjectFile? { files.count + known.count == 1 ? (files + known).first : nil }
}

extension SubjectFiles {
    /// The same for several. One bad file does not keep the others out.
    func addAll(_ sources: [URL], to subject: Subject) throws -> Added {
        var added = Added(), failure: (any Error)?
        for source in sources {
            let before = contents(of: subject).documents, known = Set(before.map(\.id))
            let name = source.deletingPathExtension().lastPathComponent
            let place = Self.place(for: name, among: before)
            do {
                added.versions += try add(source, to: subject)
                let now = contents(of: subject).documents
                let new = now.filter { !known.contains($0.id) }
                added.files += new
                if new.isEmpty { added.known += now.filter { $0.folder == place && $0.name == name } }
            } catch {
                failure = error
            }
        }
        if added.files.isEmpty, added.known.isEmpty, let failure { throw failure }
        return added
    }
}
