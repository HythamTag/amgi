//
//  DuplicatesView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 13.09.2026.
//

import AppShared
package import SwiftUI
import Theme
import AnkiKit

@MainActor
package struct DuplicatesView: View {
    @Environment(\.palette) private var palette

    @State private var model = DuplicatesModel()
    @State private var expanded: Set<DuplicateGroup.ID> = []
    @State private var edited: NoteRecord?

    package init() {}

    package var body: some View {
        content
            .background(palette.background)
            .navigationTitle(L("Duplicates"))
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.load() }
            .sheet(item: $edited) { note in
                NoteEditingDestinationView(note: note) { Task { await model.load() } }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(let message):
            ContentUnavailableView {
                Label(L("Couldn't Check for Duplicates"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button(L("Try Again")) { Task { await model.load() } }
            }

        case .loaded(let groups) where groups.isEmpty:
            ContentUnavailableView(
                L("No Duplicates"),
                systemImage: "checkmark.circle",
                description: Text("No two cards have the same question.", bundle: .module)
            )

        case .loaded(let groups):
            groupList(groups)
        }
    }

    private func groupList(_ groups: [DuplicateGroup]) -> some View {
        List {
            Section {
                ForEach(groups) { group in
                    groupRow(group)
                }
            } header: {
                Text("\(groups.count) groups", bundle: .module)
            } footer: {
                Text("Cards are the same when their questions have the same words. Bold and colours do not count.", bundle: .module)
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
        .listStyle(.insetGrouped)
        .refreshable { await model.load() }
    }

    private func deleteButton(_ note: NoteRecord, from group: DuplicateGroup) -> some View {
        Button(L("Delete"), systemImage: "trash", role: .destructive) { Task { await model.delete(note, from: group) } }
    }

    @ViewBuilder
    private func groupRow(_ group: DuplicateGroup) -> some View {
        DisclosureGroup(isExpanded: expansionBinding(group)) {
            ForEach(model.notesByGroup[group.id] ?? []) { note in
                HStack(spacing: 0) {
                    Button { edited = note } label: {
                        DuplicateNoteRow(note: note)
                    }
                    .buttonStyle(.plain)
                    MoreMenu(for: group.value) { deleteButton(note, from: group) }
                }
                .swipeActions { deleteButton(note, from: group) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(group.value)
                    .amgiFont(.body)
                    .lineLimit(1)
                Text("\(group.noteIDs.count) cards", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private func expansionBinding(_ group: DuplicateGroup) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(group.id) },
            set: { isExpanded in
                if isExpanded {
                    expanded.insert(group.id)
                    Task { await model.loadNotes(for: group) }
                } else {
                    expanded.remove(group.id)
                }
            }
        )
    }
}

private struct DuplicateNoteRow: View {
    @Environment(\.palette) private var palette

    let note: NoteRecord

    private var remainder: String {
        note.flds
            .split(separator: "\u{1f}", omittingEmptySubsequences: false)
            .dropFirst()
            .joined(separator: " · ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(remainder.isEmpty ? L("No other fields") : remainder)
                .amgiFont(.body)
                .foregroundStyle(remainder.isEmpty ? palette.textSecondary : palette.textPrimary)
                .lineLimit(2)
            if !note.tags.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(note.tags.trimmingCharacters(in: .whitespaces))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }
}
