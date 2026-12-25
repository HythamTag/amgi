//
//  TemplateFiles.swift
//  SubjectsFeature
//

import Foundation

/// Own templates: PDFs in a folder that the Files app shows too.
struct TemplateFiles: Sendable {
    let root: URL

    init(root: URL = .documentsDirectory.appending(path: "Templates", directoryHint: .isDirectory)) {
        self.root = root
    }

    func all() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return files
            .filter { $0.pathExtension.lowercased() == "pdf" }
            .sorted { $0.deletingPathExtension().lastPathComponent.localizedStandardCompare($1.deletingPathExtension().lastPathComponent) == .orderedAscending }
    }

    /// A PDF or a picture. A name that is taken gets a number.
    @discardableResult
    func add(_ data: Data, name: String) throws -> URL {
        guard let pdf = PrintedPages.pdf(from: data) else { throw SubjectFileError.unreadable(name) }
        guard let name = SubjectFiles.cleaned(name) else { throw SubjectFileError.emptyName }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = SubjectFiles.freeURL(name, "pdf", in: root)
        try pdf.write(to: url, options: .atomic)
        return url
    }

    /// Pages that already use it keep their own copy.
    func delete(_ template: URL) throws {
        try FileManager.default.removeItem(at: template)
    }
}
