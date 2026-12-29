//
//  TagsView.swift
//  BrowseFeature
//

import AnkiClients
import AppShared
import Dependencies
import Foundation
import SwiftUI
import SwiftUINavigation
import Theme
import UI

/// Every tag in the collection. Tapping one shows its notes in the list
/// behind the sheet; renaming and deleting apply to all of them.
struct TagsView: View {
    let onShow: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var model = TagsModel()
    @State private var searchText = ""
    @State private var renaming: String?
    @State private var newName = ""
    @State private var deleting: String?

    var body: some View {
        NavigationStack {
            List {
                ForEach(matches, id: \.self, content: row)
                    .groupedRows()
            }
            .groupedPage()
            .overlay { placeholder }
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle(L("Tags"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .disabled(model.isWorking)
        }
        .modifier(TagDialogs(model: model, renaming: $renaming, newName: $newName, deleting: $deleting))
        .task { await model.load() }
    }

    private var matches: [String] {
        let tags = model.tags ?? []
        return searchText.isEmpty ? tags : tags.filter { $0.localizedStandardContains(searchText) }
    }

    private func row(_ tag: String) -> some View {
        HStack(spacing: 0) {
            Button {
                onShow(tag)
                dismiss()
            } label: {
                Text(tag.replacing("::", with: " › "))
                    .foregroundStyle(palette.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            MoreMenu(for: tag) { actions(tag) }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) { actions(tag) }
        .contextMenu { actions(tag) }
    }

    @ViewBuilder
    private func actions(_ tag: String) -> some View {
        Button(L("Delete"), systemImage: "trash", role: .destructive) { deleting = tag }
        Button(L("Rename"), systemImage: "pencil") {
            newName = tag
            renaming = tag
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(L("Clear Unused Tags")) { Task { await model.clearUnused() } }
                .disabled(model.tags?.isEmpty != false)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(L("Done")) { dismiss() }
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        if model.tags == nil {
            ProgressView()
        } else if model.tags?.isEmpty == true {
            ContentUnavailableView(
                L("No Tags"),
                systemImage: "tag",
                description: Text("Tags you add to cards appear here.", bundle: .module)
            )
        } else if matches.isEmpty {
            ContentUnavailableView.search(text: searchText)
        }
    }
}

private struct TagDialogs: ViewModifier {
    @Bindable var model: TagsModel
    @Binding var renaming: String?
    @Binding var newName: String
    @Binding var deleting: String?

    func body(content: Content) -> some View {
        content
            .alert(L("Rename Tag"), isPresented: Binding($renaming), presenting: renaming) { tag in
                TextField(L("New name"), text: $newName)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button(L("Rename")) { Task { await model.rename(tag, to: newName) } }
                Button(L("Cancel"), role: .cancel) {}
            } message: { _ in
                Text("The new name applies to every card with this tag.", bundle: .module)
            }
            .alert(L("Delete Tag?"), isPresented: Binding($deleting), presenting: deleting) { tag in
                Button(L("Delete"), role: .destructive) { Task { await model.delete(tag) } }
                Button(L("Cancel"), role: .cancel) {}
            } message: { tag in
                Text("“\(tag)” is removed from every card. The cards themselves stay.", bundle: .module)
            }
            .alert(L("Unused Tags Cleared"), isPresented: Binding($model.cleanupCount), presenting: model.cleanupCount) { _ in
                Button(L("OK")) {}
            } message: { count in
                Text(count == 0
                    ? L("Every tag is still in use.")
                    : L("Removed \(count) tags that no card was using."))
            }
            .alert(L("The tags were not changed"), isPresented: Binding($model.errorMessage), presenting: model.errorMessage) { _ in
                Button(L("OK")) {}
            } message: { message in
                Text(message)
            }
    }
}

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        $0.tagClient.getAllTags = { ["anatomy", "anatomy::heart", "grammar", "n5", "vocab"] }
    }
    TagsView { _ in }
}
#endif
