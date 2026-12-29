//
//  BackupsView.swift
//  SubjectsFeature
//

import AppShared
package import SwiftUI
import Theme
import UI
import UniformTypeIdentifiers

/// When everything was backed up, where to, and the way back.
package struct BackupsView: View {
    private let store: FolderStore
    @State private var keeper = BackupKeeper.shared
    @State private var chosen: Backup?
    @State private var picks: Pick?
    @State private var isPicking = false
    @State private var sizes: [Backup.ID: Int64] = [:]
    @State private var error: String?
    @Environment(\.palette) private var palette

    private enum Pick { case place, other }

    package init(store: FolderStore) { self.store = store }

    package var body: some View {
        List {
            Group {
                stateSection
                folderSection
                backSection
            }
            .groupedRows()
        }
        .groupedPage()
        .navigationTitle(L("Backups"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await keeper.load() }
        .task(id: keeper.all) { await measure() }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder]) { picked($0) }
        .overlay(alignment: .bottom) {
            FeedbackToast(feedback: keeper.done, onDismiss: { keeper.done = nil }).padding(.bottom, AmgiSpacing.xl)
        }
        .task(id: keeper.done) {
            guard keeper.done != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { keeper.done = nil }
        }
        .subjectError($error)
    }

    // MARK: Now

    private var stateSection: some View {
        Section {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: isFresh ? "checkmark.circle.fill" : "clock.badge.exclamationmark")
                    .imageScale(.large)
                    .foregroundStyle(isFresh ? palette.accent : palette.warning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(keeper.all.first.map { L("Last backup: \(Self.text($0.date))") } ?? L("No Backup Yet"))
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                    if let problem = keeper.problem {
                        Text(problem).amgiFont(.caption).foregroundStyle(palette.danger)
                    }
                }
                Spacer(minLength: AmgiSpacing.sm)
                if keeper.isWorking { ProgressView() }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("backups.last")
            Button(L("Back Up Now"), systemImage: "arrow.clockwise") { perform(L("Backed up")) { try await keeper.makeNow() } }
                .disabled(keeper.isWorking)
                .accessibilityIdentifier("backups.now")
        } footer: {
            Text("Once a day, when you leave the app, it backs up your writing and your cards. Your PDFs and videos are not in it.", bundle: .module)
        }
    }

    /// Two days without the app are nothing special.
    private var isFresh: Bool { keeper.problem == nil && keeper.all.first.map { $0.date.timeIntervalSinceNow > -3 * 86_400 } ?? false }

    // MARK: Outside the app

    private var folderSection: some View {
        Section {
            if keeper.hasFolder {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Label(keeper.folderName ?? L("Not there now"), systemImage: "folder").foregroundStyle(palette.textPrimary)
                        if let problem = keeper.folderProblem {
                            Text(problem).amgiFont(.caption).foregroundStyle(palette.danger)
                        }
                    }
                    Spacer(minLength: AmgiSpacing.md)
                    MoreMenu(for: keeper.folderName ?? L("Folder")) { stopButton }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) { stopButton }
                .contextMenu { stopButton }
                Button(L("Choose Another Folder…")) { pick(.place) }
            } else {
                Button(L("Choose a Folder…"), systemImage: "folder.badge.plus") { pick(.place) }
                    .accessibilityIdentifier("backups.folder")
            }
        } header: {
            Text("Also Outside the App", bundle: .module)
        } footer: {
            Text("When the app is deleted, the backups in it are gone too. Choose a folder in iCloud Drive or on this iPad, and the newest two are also there.", bundle: .module)
        }
        .disabled(keeper.isWorking)
    }

    private var stopButton: some View {
        Button(L("Stop Backing Up There"), systemImage: "minus.circle", role: .destructive) { Task { await keeper.forgetFolder() } }
    }

    // MARK: The way back

    private var backSection: some View {
        Section {
            ForEach(keeper.all) { backup in
                HStack(spacing: 0) {
                    Button { chosen = backup } label: {
                        LabeledContent {
                            if let size = sizes[backup.id] { Text(StorageUse.text(size)).monospacedDigit() }
                        } label: {
                            Text(Self.text(backup.date)).foregroundStyle(palette.textPrimary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("backups.row")
                    MoreMenu(for: Self.text(backup.date)) { deleteButton(backup) }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) { deleteButton(backup) }
                .contextMenu { deleteButton(backup) }
                .confirmationDialog(
                    L("Go back to \(Self.text(backup.date))?"),
                    isPresented: Binding(get: { chosen == backup }, set: { if !$0 { chosen = nil } }), titleVisibility: .visible
                ) { ways(backup) } message: {
                    Text("What is there now is backed up before that.", bundle: .module)
                }
            }
            Button(L("Use a Backup From Another Place…"), systemImage: "folder") { pick(.other) }
                .accessibilityIdentifier("backups.other")
        } header: {
            Text("Go Back", bundle: .module)
        } footer: {
            Text("Tap a day to get your writing or your cards back as they were then. The last \(Backups.days) days stay.", bundle: .module)
        }
        .disabled(keeper.isWorking)
    }

    private func deleteButton(_ backup: Backup) -> some View {
        Button(L("Delete"), systemImage: "trash", role: .destructive) { perform(nil) { try await keeper.delete(backup) } }
    }

    @ViewBuilder
    private func ways(_ backup: Backup) -> some View {
        Button(L("My Writing")) { goBack([.writing], to: backup) }
        Button(L("My Cards")) { goBack([.cards], to: backup) }
        Button(L("Writing and Cards")) { goBack([.writing, .cards], to: backup) }
        Button(L("Cancel"), role: .cancel) {}
    }

    private func goBack(_ parts: Set<BackupKeeper.Part>, to backup: Backup) {
        perform(L("Everything is back as it was then.")) { try await keeper.putBack(parts, of: backup, in: store) }
    }

    // MARK: Doing it

    private func pick(_ new: Pick) {
        picks = new
        isPicking = true
    }

    private func picked(_ result: Result<URL, any Error>) {
        let wish = picks
        picks = nil
        perform(wish == .place ? L("The newest backup is there now.") : nil) {
            let folder = try result.get()
            if wish == .place { return try await keeper.choose(folder) }
            let found = try await keeper.others(in: folder)
            await keeper.load()
            chosen = found.first.flatMap { new in keeper.all.first { $0.date == new.date } }
        }
    }

    private func perform(_ done: String?, _ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
                keeper.done = done
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func measure() async {
        let folders = keeper.all.map(\.url)
        let found = await Self.sizes(of: folders)
        sizes = Dictionary(uniqueKeysWithValues: zip(keeper.all.map(\.id), found))
    }

    @concurrent
    private nonisolated static func sizes(of folders: [URL]) async -> [Int64] {
        folders.map { folder in
            var sum: Int64 = 0
            StorageUse.each(in: folder) { _, size in sum += size }
            return sum
        }
    }

    /// "Today at 14:20", and with the day for older ones.
    private static func text(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }
}
