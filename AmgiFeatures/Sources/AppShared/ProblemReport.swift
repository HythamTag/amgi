//
//  ProblemReport.swift
//  AppShared
//

import AppCore
import Foundation
import OSLog
package import SwiftUI
import Theme
import UI
import UIKit

/// How everything looked when something went wrong, what was done before it, and
/// a few words. It stays on the device until someone reads it over the cable.
package struct ProblemReport: Identifiable {
    package let id = UUID()
    private let date = Date.now
    fileprivate let picture: UIImage?
    private let steps: [String]

    /// Now, with everything that is on the screen.
    @MainActor
    package init(hasPicture: Bool = true) {
        steps = LastSteps.lines()
        let window = hasPicture ? UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first : nil
        picture = window.map { window in
            UIGraphicsImageRenderer(bounds: window.bounds).image { _ in _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) }
        }
    }

    /// The newest of them. More nobody reads.
    private nonisolated static let most = 40
    private nonisolated static var folder: URL { .applicationSupportDirectory.appending(path: "Reports", directoryHint: .isDirectory) }

    /// - Returns: its folder, for the log.
    @concurrent
    fileprivate func save(words: String) async throws -> URL {
        let place = Self.folder.appending(path: date.formatted(.iso8601.timeSeparator(.omitted)), directoryHint: .isDirectory), files = FileManager.default
        try files.createDirectory(at: place, withIntermediateDirectories: true)
        try Data(words.utf8).write(to: place.appending(path: "words.txt"))
        try Data(steps.joined(separator: "\n").utf8).write(to: place.appending(path: "steps.txt"))
        if let picture = picture?.jpegData(compressionQuality: 0.8) { try picture.write(to: place.appending(path: "screen.jpg")) }
        let all = try files.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil).sorted { $0.lastPathComponent < $1.lastPathComponent }
        for old in all.dropLast(Self.most) { try? files.removeItem(at: old) }
        return place
    }

    /// To read it can take a long time, so it comes when the rest is safe.
    @concurrent
    fileprivate func addLog(to place: URL) async {
        try? Data(Self.log(since: date.addingTimeInterval(-180)).joined(separator: "\n").utf8).write(to: place.appending(path: "log.txt"))
    }

    /// What the app itself said in the last minutes.
    private nonisolated static func log(since start: Date) -> [String] {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier), let entries = try? store.getEntries(at: store.position(date: start)) else { return [] }
        return entries.suffix(4000).map { "\($0.date.formatted(.iso8601)) \($0.composedMessage)" }
    }
}

package struct ProblemSheet: View {
    private let report: ProblemReport
    private let onSaved: () -> Void

    @State private var words = ""
    @State private var isSaving = false
    @State private var error: String?
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    package init(_ report: ProblemReport, onSaved: @escaping () -> Void) {
        self.report = report
        self.onSaved = onSaved
    }

    package var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("What went wrong?"), text: $words, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($isTyping)
                        .accessibilityIdentifier("problem.words")
                } footer: {
                    Text("It is saved with your last steps, on this iPad only. Nothing is sent.", bundle: .module)
                }
                if let picture = report.picture {
                    Section(L("The Screen Just Now")) {
                        Image(uiImage: picture)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 360)
                            .accessibilityLabel(L("Picture of the screen"))
                    }
                }
                if let error { Text(error).amgiFont(.body).foregroundStyle(palette.danger) }
            }
            .groupedPage()
            .navigationTitle(L("Something's Wrong"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save"), action: save)
                        .disabled(isSaving)
                        .accessibilityIdentifier("problem.save")
                }
            }
            .onAppear { isTyping = true }
        }
    }

    private func save() {
        isSaving = true
        Task {
            do {
                let place = try await report.save(words: words)
                // Nobody has to wait for the log.
                Task(priority: .utility) { [report] in await report.addLog(to: place) }
                dismiss()
                onSaved()
            } catch {
                self.error = error.localizedDescription
                isSaving = false
            }
        }
    }
}
