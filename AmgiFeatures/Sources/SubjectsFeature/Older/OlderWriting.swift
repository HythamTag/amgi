//
//  OlderWriting.swift
//  SubjectsFeature
//

import Foundation
import Observation
import PencilKit
import Theme

/// Looks through the older versions of an open document. They are shown from a
/// copy, so looking changes nothing.
@Observable @MainActor
final class OlderWriting: Identifiable {
    let versions: [WritingHistory.Version]
    /// The document as it was in the chosen version.
    let preview: DocumentModel
    let name: String
    /// The chosen version. Behind the last one is how it is now.
    var place: Int
    /// What someone did next.
    private(set) var change = ""
    var error: String?

    @ObservationIgnored private let history: WritingHistory
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var shown: Int?

    /// - Returns: `nil` when this document keeps no older versions.
    init?(of model: DocumentModel) {
        guard let history = model.folder.history else { return nil }
        model.save()
        self.history = history
        name = model.file.name
        versions = history.versions()
        // The latest one: most of the time someone wants to undo what they
        // did last.
        place = max(versions.count - 1, 0)
        let real = model.folder.url
        folder = URL.temporaryDirectory
            .appending(path: "Older Writing/\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: real.lastPathComponent, directoryHint: .isDirectory)
        Self.lay(history.files(of: versions.last), from: real, in: folder)
        preview = DocumentModel(file: model.file, folder: WritingFolder(url: folder), subject: model.subject)
        preview.keepsPlace = false
        preview.colour = model.colour
        preview.setMode(.read)
        preview.map?.isFixed = true
        // An own page can be younger than this version.
        if preview.pageCount > 0 { preview.show(page: preview.layout.order.contains(model.currentPage) ? model.currentPage : model.currentSlide) }
    }

    var version: WritingHistory.Version? { versions.indices.contains(place) ? versions[place] : nil }

    /// "Yesterday, 21:10"
    static func text(_ date: Date) -> String {
        let style = DateFormatter()
        style.dateStyle = .medium
        style.timeStyle = .short
        style.doesRelativeDateFormatting = true
        return style.string(from: date)
    }

    /// Puts the chosen version on screen, at the page where something changed.
    func show() {
        guard shown != place else { return }
        let old = version, files = history.files(of: old)
        if shown != nil {
            Self.lay(files, from: history.writing, in: folder)
            preview.reload()
            preview.map?.isFixed = true
        }
        shown = place
        guard let old else {
            change = ""
            return
        }
        let changes = changes(after: old, files)
        change = history.wentBack(after: old)
            ? L("Before you went back to an older version") : WritingChange.text(changes, isBoard: preview.isBoard, in: preview.index)
        if let page = changes.lazy.compactMap(\.page).first, preview.layout.pages.indices.contains(page) { preview.show(page: page) }
    }

    private func changes(after old: WritingHistory.Version, _ files: [String: URL]) -> [WritingChange] {
        let next = history.files(of: versions.indices.contains(place + 1) ? versions[place + 1] : nil)
        let ink = history.changed(after: old).compactMap { name -> WritingChange.Ink? in
            guard let key = InkKey(fileName: name) else { return nil }
            return WritingChange.Ink(key: key, before: lines(in: files[name]), after: lines(in: next[name]))
        }
        return WritingChange.all(from: index(files), to: index(next), ink: ink)
    }

    private func index(_ files: [String: URL]) -> WritingIndex {
        guard let file = files["index.json"], let data = try? Data(contentsOf: file) else { return WritingIndex() }
        return (try? JSONDecoder().decode(WritingIndex.self, from: data)) ?? WritingIndex()
    }

    private func lines(in file: URL?) -> Int {
        guard let file, let data = try? Data(contentsOf: file), let ink = try? PKDrawing(data: data) else { return 0 }
        return ink.strokes.count
    }

    /// Puts these files into the copy, with the pictures and formulas of the
    /// document. A copy on the same disk takes no room.
    private static func lay(_ files: [String: URL], from real: URL, in folder: URL) {
        let manager = FileManager.default
        try? manager.removeItem(at: folder)
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let all = (try? manager.contentsOfDirectory(at: real, includingPropertiesForKeys: [.isRegularFileKey])) ?? []
        for file in all where ["formula-", "picture-", "writing-", "print-"].contains(where: file.lastPathComponent.hasPrefix) {
            try? manager.copyItem(at: file, to: folder.appending(path: file.lastPathComponent))
        }
        for (name, file) in files { try? manager.copyItem(at: file, to: folder.appending(path: name)) }
    }

    /// The copy is not needed any more.
    func close() {
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    }
}

extension InkKey {
    init?(fileName: String) {
        guard fileName.hasSuffix(".ink") else { return nil }
        let name = fileName.dropLast(4)
        if name.hasPrefix("page-"), let number = Int(name.dropFirst(5)), number > 0 {
            self = .page(number - 1)
        } else if name.hasPrefix("sheet-"), let id = UUID(uuidString: String(name.dropFirst(6))) {
            self = .sheet(id)
        } else if name.hasPrefix("derivation-"), let id = UUID(uuidString: String(name.dropFirst(11))) {
            self = .derivation(id)
        } else {
            return nil
        }
    }
}

extension DocumentModel {
    /// Everything on it as it was then.
    /// - Returns: how it was until now, to undo this.
    func goBack(to version: WritingHistory.Version) throws -> WritingHistory.Version? {
        save()
        guard let history = folder.history else { return nil }
        defer { reload() }
        return try history.goBack(to: version)
    }
}
