//
//  MediaCheckResultView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 29.04.2026.
//

package import SwiftUI
import Theme
import UI
import AnkiClients
import AnkiKit
import Dependencies

package struct MediaCheckResultView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var model = MediaCheckModel()
    @State private var showEmptyTrashConfirm = false

    package init() {}

    package var body: some View {
        Group {
            if model.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.background)
            } else if let result = model.currentResult {
                contentList(result: result)
            } else {
                ContentUnavailableView {
                    Label(L("That didn't work"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text(model.actionMessage ?? L("The pictures and sounds could not be checked."))
                } actions: {
                    Button(L("Try Again")) { Task { await model.runMediaCheck() } }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.background)
            }
        }
        .background(palette.background)
        .navigationTitle(L("Pictures and Sounds"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            Text(model.actionFailed ? "That didn't work" : "Done", bundle: .module),
            isPresented: $model.showActionAlert
        ) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.actionMessage ?? "")
        }
        .alert(
            L("Delete them for good?"),
            isPresented: $showEmptyTrashConfirm
        ) {
            Button(L("Delete for Good"), role: .destructive) {
                Task { await model.emptyTrash() }
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("The files in the trash are deleted. They cannot be brought back.", bundle: .module)
        }
        .task { await model.runMediaCheck() }
    }

}

private extension MediaCheckResultView {
    func contentList(result: MediaCheckResult) -> some View {
        List {
            summarySection(result: result)
            if !result.missing.isEmpty { missingSection(result: result) }
            if !result.unused.isEmpty { unusedSection(result: result) }
            if result.haveTrash || !result.unused.isEmpty { trashSection(result: result) }
        }
        .groupedPage()
    }

    func summarySection(result: MediaCheckResult) -> some View {
        Section {
            Label(
                L("\(result.missing.count) files are missing"),
                systemImage: "exclamationmark.triangle"
            )
            .amgiStatusText(result.missing.isEmpty ? .neutral : .danger)
            .listRowBackground(palette.surfaceElevated)

            Label(
                L("\(result.unused.count) files are not on any card"),
                systemImage: "archivebox"
            )
            .amgiStatusText(result.unused.isEmpty ? .neutral : .warning)
            .listRowBackground(palette.surfaceElevated)

            if !result.report.isEmpty {
                DisclosureGroup(L("Details")) {
                    Text(result.report)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .listRowBackground(palette.surfaceElevated)
            }
        } header: {
            Text(L("What Was Found"))
        }
    }

    func missingSection(result: MediaCheckResult) -> some View {
        Section {
            ForEach(result.missing.prefix(200), id: \.self) { file in
                Label(file, systemImage: "questionmark.circle")
                    .amgiStatusText(.danger, font: .caption)
                    .listRowBackground(palette.surfaceElevated)
            }
            if result.missing.count > 200 {
                Text("…and \(result.missing.count - 200) more", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .listRowBackground(palette.surfaceElevated)
            }
        } header: {
            Text(L("Missing"))
        }
    }

    func unusedSection(result: MediaCheckResult) -> some View {
        Section {
            ForEach(result.unused.prefix(200), id: \.self) { file in
                Label(file, systemImage: "tray")
                    .amgiStatusText(.warning, font: .caption)
                    .listRowBackground(palette.surfaceElevated)
            }
            if result.unused.count > 200 {
                Text("…and \(result.unused.count - 200) more", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .listRowBackground(palette.surfaceElevated)
            }
        } header: {
            Text(L("Not on Any Card"))
        }
    }

    func trashSection(result: MediaCheckResult) -> some View {
        Section {
            if !result.unused.isEmpty {
                Button {
                    Task { await model.trashUnused(filenames: result.unused) }
                } label: {
                    if model.isTrashingUnused {
                        HStack {
                            Text("Move These to the Trash", bundle: .module)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ProgressView()
                        }
                    } else {
                        Label(L("Move These to the Trash"), systemImage: "trash")
                    }
                }
                .disabled(model.isTrashingUnused)
                .listRowBackground(palette.surfaceElevated)
            }

            if result.haveTrash {
                Button(role: .destructive) {
                    showEmptyTrashConfirm = true
                } label: {
                    if model.isDeletingTrash {
                        HStack {
                            Text("Deleting…", bundle: .module)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ProgressView()
                        }
                    } else {
                        Label(L("Delete the Trash for Good…"), systemImage: "trash.slash")
                    }
                }
                .disabled(model.isDeletingTrash)
                .listRowBackground(palette.surfaceElevated)

                Button {
                    Task { await model.restoreTrash() }
                } label: {
                    if model.isRestoringTrash {
                        HStack {
                            Text("Put the Files Back", bundle: .module)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ProgressView()
                        }
                    } else {
                        Label(L("Put the Files Back"), systemImage: "arrow.uturn.backward")
                    }
                }
                .disabled(model.isRestoringTrash)
                .listRowBackground(palette.surfaceElevated)
            }
        }
    }

}

// MARK: - Preview

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        $0.mediaClient.checkMedia = {
            MediaCheckResult(
                missing: ["audio_こんにちは.mp3", "diagram_42.png"],
                unused: ["old_cover.jpg", "unused_clip.mp3", "stale.png"],
                missingNoteIDs: [],
                report: "2 missing, 3 unused files found.",
                haveTrash: true
            )
        }
    }
    return NavigationStack {
        MediaCheckResultView()
    }
}
#endif
