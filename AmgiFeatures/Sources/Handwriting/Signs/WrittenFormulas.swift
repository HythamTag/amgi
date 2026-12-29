//
//  WrittenFormulas.swift
//  Handwriting
//

import CryptoKit
package import Foundation
package import PencilKit

/// Keeps the writing behind the formulas of the formula window on this device.
/// When one is changed later, the writing is on the paper again.
package final class WrittenFormulas: Sendable {
    package static let shared = WrittenFormulas(folder: .applicationSupportDirectory.appending(path: "Handwriting/Formulas"))

    private let folder: URL
    private let most: Int

    /// - Parameter most: the oldest go when there are more.
    package init(folder: URL, most: Int = 500) {
        self.folder = folder
        self.most = most
    }

    /// Spaces in LaTeX change nothing.
    private func file(_ tex: String) -> URL {
        let name = SHA256.hash(data: Data(tex.filter { !$0.isWhitespace }.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: name + ".ink")
    }

    package func ink(of tex: String) -> PKDrawing? {
        guard !tex.allSatisfy(\.isWhitespace) else { return nil }
        return (try? Data(contentsOf: file(tex))).flatMap { try? PKDrawing(data: $0) }
    }

    package func keep(_ ink: PKDrawing, as tex: String) throws {
        guard !ink.strokes.isEmpty, !tex.allSatisfy(\.isWhitespace) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try ink.dataRepresentation().write(to: file(tex), options: .atomic)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        guard files.count > most else { return }
        let dates = files.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        for (old, _) in dates.sorted(by: { $0.1 < $1.1 }).prefix(files.count - most) { try? FileManager.default.removeItem(at: old) }
    }
}
