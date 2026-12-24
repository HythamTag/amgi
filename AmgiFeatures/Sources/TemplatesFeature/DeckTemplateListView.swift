//
//  DeckTemplateListView.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

package import SwiftUI
import Theme
import UI
import AnkiClients
import AnkiKit
import Dependencies
import SwiftUINavigation

/// Every notetype; a tap opens its templates.
package struct DeckTemplateListView: View {
    @Environment(\.palette) private var palette

    @State private var model = DeckTemplateListModel()
    @State private var searchText = ""
    @State private var editorTarget: TemplateEditorTarget?
    @State private var renameTarget: NotetypeNameId?
    @State private var newName = ""
    @State private var deleteTarget: NotetypeNameId?

    package init() {}

    private var entries: [NotetypeNameId] {
        filterDeckTemplateEntries(model.entries, searchText: searchText)
    }

    package var body: some View {
        List {
            Section {
                ForEach(entries, id: \.id) { row($0) }
            }
            .groupedRows()
        }
        .groupedPage()
        .overlay { emptyState }
        .navigationTitle(L("Card Templates"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: L("Search notetypes"))
        .sheet(item: $editorTarget) { target in
            TemplateEditorView(
                notetypeId: target.id,
                initialTemplateIndex: target.initialTemplateIndex,
                mode: .manager
            )
        }
        .alert(L("Rename notetype"), isPresented: Binding($renameTarget), presenting: renameTarget) { target in
            TextField(L("New name"), text: $newName)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Save")) { Task { await model.rename(target, to: newName) } }
        }
        .alert(L("Delete notetype"), isPresented: Binding($deleteTarget), presenting: deleteTarget) { target in
            Button(L("Delete"), role: .destructive) { Task { await model.delete(target) } }
            Button(L("Cancel"), role: .cancel) {}
        } message: { target in
            Text("Delete \"\(target.name)\"? Cards using this notetype will be removed too.", bundle: .module)
        }
        .alert(
            L("Couldn't update notetype"), isPresented: Binding($model.actionError), presenting: model.actionError
        ) { _ in
            Button(L("OK"), role: .cancel) {}
        } message: { reason in
            Text(reason)
        }
        .task { await model.loadTemplates() }
    }

    private func row(_ entry: NotetypeNameId) -> some View {
        Button {
            editorTarget = TemplateEditorTarget(id: entry.id, initialTemplateIndex: 0)
        } label: {
            Text(entry.name)
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) { actions(for: entry) }
        .contextMenu { actions(for: entry) }
    }

    @ViewBuilder
    private func actions(for entry: NotetypeNameId) -> some View {
        Button(L("Delete"), systemImage: "trash", role: .destructive) { deleteTarget = entry }
        Button(L("Rename"), systemImage: "pencil") {
            newName = entry.name
            renameTarget = entry
        }
        .tint(palette.accent)
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.isLoading {
            ProgressView()
        } else if let loadError = model.loadError {
            ContentUnavailableView(
                L("Could not load templates"),
                systemImage: "exclamationmark.triangle",
                description: Text(loadError)
            )
        } else if model.entries.isEmpty {
            ContentUnavailableView(
                L("No notetypes"),
                systemImage: "square.stack.3d.up.slash",
                description: Text("This collection has no notetypes yet.", bundle: .module)
            )
        } else if entries.isEmpty {
            ContentUnavailableView.search(text: searchText)
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        $0.notetypesClient.listAll = {
            [
                NotetypeNameId(id: NotetypeID(1), name: "Basic"),
                NotetypeNameId(id: NotetypeID(2), name: "Basic (and reversed card)"),
                NotetypeNameId(id: NotetypeID(3), name: "Cloze"),
            ]
        }
    }
    return NavigationStack {
        DeckTemplateListView()
    }
}
#endif
