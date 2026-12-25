//
//  DocumentContentsSheet.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI
import UIKit

/// All pages, all derivations, and a search through the text.
struct DocumentContentsSheet: View {
    enum Tab: Hashable { case pages, derivations }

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
                } else if tab == .pages {
                    pages
                } else {
                    derivations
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
                hits = model.find(searchText)
                foundText = searchText
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close")) { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Picker(L("Show"), selection: $tab) {
                        Text("Pages", bundle: .module).tag(Tab.pages)
                        Text("Derivations", bundle: .module).tag(Tab.derivations)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
            }
        }
    }

    // MARK: Pages

    private var pages: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: AmgiSpacing.lg)], spacing: AmgiSpacing.lg) {
                    ForEach(0..<model.pageCount, id: \.self) { page in
                        Button {
                            model.show(page: page)
                            dismiss()
                        } label: {
                            PageThumbnail(model: model, page: page, isCurrent: page == model.currentPage)
                        }
                        .buttonStyle(.plain)
                        .id(page)
                    }
                }
                .padding(AmgiSpacing.lg)
            }
            .onAppear { reader.scrollTo(model.currentPage, anchor: .center) }
        }
    }

    // MARK: Derivations

    @ViewBuilder
    private var derivations: some View {
        let all = model.index.sortedDerivations
        if all.isEmpty {
            ContentUnavailableView {
                Label(L("No Derivations"), systemImage: "function")
            } description: {
                Text("Draw a loop around a formula and choose “Write Beside It”.", bundle: .module)
            }
        } else {
            List {
                ForEach(all) { derivation in
                    Button {
                        model.open(derivation)
                        dismiss()
                    } label: {
                        DerivationRow(model: model, derivation: derivation)
                    }
                }
                .groupedRows()
            }
            .groupedPage()
        }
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
                        model.show(page: hit.page, rect: hit.rect)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                            Text(hit.text)
                                .amgiFont(.body)
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(2)
                            Text("Page \(hit.page + 1)", bundle: .module)
                                .amgiFont(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }
                .groupedRows()
            }
            .groupedPage()
        }
    }
}

private struct PageThumbnail: View {
    let model: DocumentModel
    let page: Int
    let isCurrent: Bool

    @Environment(\.palette) private var palette
    @State private var picture: UIImage?

    private var ratio: CGFloat {
        let slide = model.layout.slides[page]
        return slide.width / max(slide.height, 1)
    }

    private var derivations: Int { model.index.derivations.filter { $0.page == page }.count }

    private var label: String {
        let name = L("Page \(page + 1)")
        return derivations == 0 ? name : name + ", " + L("\(derivations) derivations")
    }

    var body: some View {
        VStack(spacing: AmgiSpacing.sm) {
            Group {
                if let picture {
                    Image(uiImage: picture).resizable()
                } else {
                    Rectangle().fill(palette.surface)
                }
            }
            .aspectRatio(ratio, contentMode: .fit)
            .clipShape(.rect(cornerRadius: AmgiRadius.small))
            .overlay {
                RoundedRectangle(cornerRadius: AmgiRadius.small)
                    .strokeBorder(isCurrent ? palette.accent : palette.border, lineWidth: isCurrent ? 3 : 1)
            }
            HStack(spacing: AmgiSpacing.xs) {
                Text(verbatim: "\(page + 1)")
                    .amgiFont(.caption, .monospacedDigits)
                if derivations > 0 {
                    Label {
                        Text(verbatim: "\(derivations)")
                    } icon: {
                        Image(systemName: "function")
                    }
                    .amgiFont(.caption, .monospacedDigits)
                }
            }
            .foregroundStyle(palette.textSecondary)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .task(id: page) { picture = await model.renderer.image(page: page, pixels: 440) }
    }
}

private struct DerivationRow: View {
    let model: DocumentModel
    let derivation: Derivation

    @Environment(\.palette) private var palette
    @State private var formula: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            HStack(spacing: AmgiSpacing.sm) {
                Text(model.title(of: derivation))
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                Spacer(minLength: AmgiSpacing.sm)
                Text("Page \(derivation.page + 1)", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            if let formula {
                Image(uiImage: formula)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 460, maxHeight: 90, alignment: .leading)
                    .clipShape(.rect(cornerRadius: AmgiRadius.small))
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, AmgiSpacing.xs)
        .task(id: derivation.id) {
            formula = await model.renderer.image(
                page: derivation.page, region: derivation.rect, pixels: min(derivation.rect.width * 2, 1400)
            )
        }
    }
}
