//
//  PDFPasswords.swift
//  SubjectsFeature
//

import AppCore
import Foundation
import PDFKit
import Synchronization

/// The passwords of PDFs. A course mostly has one for all its files, so each
/// new file is tried with those that opened others.
final class PDFPasswords: Sendable {
    static let shared: PDFPasswords = {
        let secret = DeviceSecret(service: "com.amgiapp.subjects", account: "pdf")
        return PDFPasswords(load: { secret.data }, save: { secret.save($0) })
    }()

    private struct Known {
        /// In the keychain, the last one first.
        var kept: [String]
        /// Until the app closes.
        var now: [String] = []
    }

    private let known = Mutex<Known?>(nil)
    private let load: @Sendable () -> Data?
    private let save: @Sendable (Data?) -> Void

    init(load: @escaping @Sendable () -> Data?, save: @escaping @Sendable (Data?) -> Void) {
        self.load = load
        self.save = save
    }

    var all: [String] { read { $0.now + $0.kept } }
    var keptCount: Int { read { $0.kept.count } }

    /// - Parameter keeps: also when the app is opened again.
    func add(_ password: String, keeps: Bool) {
        read { known in
            guard keeps else {
                if !known.now.contains(password), !known.kept.contains(password) { known.now.insert(password, at: 0) }
                return
            }
            known.now.removeAll { $0 == password }
            known.kept.removeAll { $0 == password }
            known.kept.insert(password, at: 0)
            save(try? JSONEncoder().encode(known.kept))
        }
    }

    func forget() {
        read { known in
            known = Known(kept: [])
            save(nil)
        }
    }

    private func read<Value: Sendable>(_ use: (inout Known) -> Value) -> Value {
        known.withLock { known in
            var now = known ?? Known(kept: load().flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [])
            defer { known = now }
            return use(&now)
        }
    }
}

extension PDFDocument {
    /// With a password that is known already, if it needs one. `nil` for a file
    /// that is no PDF.
    static func opened(_ url: URL, _ passwords: PDFPasswords = .shared) -> PDFDocument? {
        guard let document = PDFDocument(url: url) else { return nil }
        if document.isLocked { _ = passwords.all.first { document.unlock(withPassword: $0) } }
        return document
    }

    /// `nil` also for a PDF whose password nobody typed yet.
    static func readable(_ url: URL) -> PDFDocument? {
        opened(url).flatMap { $0.isLocked ? nil : $0 }
    }
}
