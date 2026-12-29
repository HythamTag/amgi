//
//  FormulaRepair.swift
//  SubjectsFeature
//

import Foundation
import Observation

/// Until version 40 the picture of a formula could be taken before its letters
/// were there: it was empty then, or some signs were missing. Every old one is
/// made once more. Its file keeps its name, so that nothing that shows it, and
/// no step back, has to know.
@Observable @MainActor
final class FormulaRepair {
    struct Formula: Hashable, Sendable {
        let tex: String, file: String
    }

    /// It only draws while it is on the screen.
    @ObservationIgnored let page = FormulaPage()
    private(set) var isAwake = false

    static let done = Notification.Name("amgi.formulas.repaired")

    /// - Returns: how many are new.
    @discardableResult
    func run(_ index: WritingIndex, in folder: URL) async -> Int {
        let old = await Self.old(in: index, folder)
        guard !old.isEmpty, !Task.isCancelled else { return 0 }
        isAwake = true
        defer { isAwake = false }
        var count = 0
        for formula in old {
            guard !Task.isCancelled else { break }
            let url = folder.appending(path: formula.file)
            guard let picture = await page.picture(of: formula.tex), FileManager.default.fileExists(atPath: url.path) else { continue }
            if (try? picture.data.write(to: url, options: .atomic)) != nil { count += 1 }
        }
        if count > 0 {
            FormulaPictures.shared.forget()
            NotificationCenter.default.post(name: Self.done, object: nil)
        }
        return count
    }

    /// Those without the mark that every new one has.
    @concurrent
    nonisolated static func old(in index: WritingIndex, _ folder: URL) async -> [Formula] {
        var all = Set<Formula>()
        if let data = try? JSONEncoder().encode(index), let json = try? JSONSerialization.jsonObject(with: data) { collect(json, &all) }
        // What was read on a side page has a file of its own.
        for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            guard url.lastPathComponent.hasPrefix("typed-"), url.pathExtension == "json", let data = try? Data(contentsOf: url),
                  let json = try? JSONSerialization.jsonObject(with: data) else { continue }
            collect(json, &all)
        }
        return all.filter { formula in
            guard let data = try? Data(contentsOf: folder.appending(path: formula.file)) else { return false }
            return !FormulaPicture.isChecked(data)
        }.sorted { $0.file < $1.file }
    }

    /// Wherever a formula stands: in a box, between words, on a page.
    private nonisolated static func collect(_ json: Any, _ all: inout Set<Formula>) {
        if let list = json as? [Any] { return list.forEach { collect($0, &all) } }
        guard let values = json as? [String: Any] else { return }
        if let tex = values["tex"] as? String, let file = values["file"] as? String, file.hasPrefix("formula-") { all.insert(Formula(tex: tex, file: file)) }
        values.values.forEach { collect($0, &all) }
    }
}
