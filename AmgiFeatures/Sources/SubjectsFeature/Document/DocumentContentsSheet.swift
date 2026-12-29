//
//  DocumentContentsSheet.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// All pages, the bookmarks, everything that was marked, and a search through
/// the text.
struct DocumentContentsSheet: View {
    enum Tab: Hashable { case pages, bookmarks, marks }

    let model: DocumentModel
    @State var tab: Tab

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var searchText = ""
    @State private var hits: [SearchHit] = []
    @State private var foundText = ""

    var body: some View {
        NavigationStack {
            Group {
                if !searchText.isEmpty {
                    results
                } else {
                    switch tab {
                    case .pages where model.map != nil:
                        if let map = model.map {
                            MapOutline(map: map) { box in
                                map.choose(box.id)
                                dismiss()
                            }
                        }
                    case .pages where model.isBoard: BoardContents(model: model) { item in
                        model.show(page: item.page, rect: item.rect)
                        dismiss()
                    }
                    case .pages: PagesGrid(model: model) { open($0) }
                    case .bookmarks: PagesGrid(model: model, onlyBookmarks: true) { open($0) }
                    case .marks: DocumentMarks(model: model) { mark in
                        if let derivation = model.index.derivations.first(where: { $0.id == mark.id }) { model.open(derivation) }
                        model.show(page: mark.page, rect: mark.rect)
                        dismiss()
                    }
                    }
                }
            }
            .background(palette.background)
            .navigationTitle(model.file.name)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: L("Search in document"))
            .task(id: searchText) {
                // Wait for a pause in the typing.
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                look()
            }
            .task {
                await model.readInk()
                if !searchText.isEmpty { look() }
            }
            .onAppear { searchText = model.found?.words ?? "" }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close"), systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                }
                if !model.isBoard { ToolbarItem(placement: .principal) {
                    Picker(L("Show"), selection: $tab) {
                        Text("Pages", bundle: .module).tag(Tab.pages)
                        Text("Bookmarks", bundle: .module).tag(Tab.bookmarks)
                        Text("Highlights", bundle: .module).tag(Tab.marks)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                } }
            }
        }
    }

    private func open(_ page: Int) {
        model.show(page: page)
        dismiss()
    }

    // MARK: Search

    private func look() {
        hits = model.find(searchText)
        foundText = searchText
    }

    @ViewBuilder
    private var results: some View {
        if hits.isEmpty {
            if foundText == searchText {
                ContentUnavailableView.search(text: searchText)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            List {
                ForEach(hits) { hit in
                    Button {
                        model.setFound(FoundWords(words: foundText, hits: hits, place: hits.firstIndex(of: hit) ?? 0))
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                            Text(hit.text)
                                .amgiFont(.body)
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(2)
                            // A board and a map have only one.
                            if !model.isBoard {
                                Text("Page \(model.index.name(of: hit.page))", bundle: .module)
                                    .amgiFont(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                    }
                }
                .groupedRows()
            }
            .groupedPage()
        }
    }
}
