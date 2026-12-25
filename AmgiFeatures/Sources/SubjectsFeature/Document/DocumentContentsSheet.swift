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
            .modifier(TextSearch(text: $searchText, isOn: model.canSearch))
            .task(id: searchText) {
                // Wait for a pause in the typing.
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                hits = model.find(searchText)
                foundText = searchText
            }
            .onAppear { searchText = model.found?.words ?? "" }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close")) { dismiss() }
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
                                Text("Page \(hit.page + 1)", bundle: .module)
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

/// Only a PDF has text to search in.
private struct TextSearch: ViewModifier {
    @Binding var text: String
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.searchable(
                text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: L("Search in document")
            )
        } else {
            content
        }
    }
}
