//
//  TrashView.swift
//  SubjectsFeature
//

import AppShared
package import SwiftUI
import Theme
import UI

/// Files and folders that were deleted. Cards have their own way back.
package struct TrashView: View {
    private let store: FolderStore

    @Environment(\.palette) private var palette
    @State private var asksToEmpty = false
    @State private var deleted: TrashItem?

    package init(store: FolderStore) { self.store = store }

    package var body: some View {
        List {
            if !store.trash.isEmpty {
                Section {
                    ForEach(store.trash) { row($0) }
                } footer: {
                    Text("A file comes back with everything you wrote on it. After 30 days it is deleted for good.", bundle: .module)
                }
                .groupedRows()
            }
        }
        .groupedPage(isLeading: true)
        .overlay {
            if store.trash.isEmpty {
                ContentUnavailableView {
                    Label(L("The Trash Is Empty"), systemImage: "trash")
                } description: {
                    Text("Files and folders you delete stay here for 30 days.", bundle: .module)
                }
            }
        }
        .navigationTitle(L("Trash"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("Empty Trash…"), role: .destructive) { asksToEmpty = true }
                    .disabled(store.trash.isEmpty)
                    .accessibilityIdentifier("trash.empty")
            }
        }
        .onAppear { store.load() }
        .alert(L("Empty the Trash?"), isPresented: $asksToEmpty) {
            Button(L("Delete for Good"), role: .destructive) { store.deleteForGood(store.trash) }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("\(store.trash.count) things are deleted for good, with everything you wrote on them. This can't be undone.", bundle: .module)
        }
        .alert(
            L("Delete “\(deleted?.name ?? "")” for Good?"),
            isPresented: Binding(get: { deleted != nil }, set: { if !$0 { deleted = nil } }),
            presenting: deleted
        ) { item in
            Button(L("Delete for Good"), role: .destructive) { store.deleteForGood([item]) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("Everything you wrote on it is deleted too. This can't be undone.", bundle: .module)
        }
    }

    private func row(_ item: TrashItem) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            Image(systemName: item.isFolder ? "folder.fill" : "doc.fill")
                .foregroundStyle(palette.textSecondary)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(item.name).foregroundStyle(palette.textPrimary)
                Text(detail(item))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            Spacer(minLength: 0)
            Button(L("Put Back"), systemImage: "arrow.uturn.backward") { store.putBack(item) }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .accessibilityIdentifier("trash.back")
            MoreMenu(for: item.name) { Button(L("Delete for Good…"), systemImage: "trash", role: .destructive) { deleted = item } }
        }
        .frame(minHeight: 44)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(L("Delete for Good"), role: .destructive) { deleted = item }
        }
        .contextMenu {
            Button(L("Put Back"), systemImage: "arrow.uturn.backward") { store.putBack(item) }
            Button(L("Delete for Good…"), systemImage: "trash", role: .destructive) { deleted = item }
        }
    }

    private func detail(_ item: TrashItem) -> String {
        let left = L("\(item.daysLeft()) days left")
        return item.isFolder ? L("folder, \(left)") : L("from \(item.from), \(left)")
    }
}
