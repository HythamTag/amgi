//
//  DeletedPagesView.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI
import UIKit

/// Pages that were deleted in the last month. They can still come back.
struct DeletedPagesView: View {
    let model: DocumentModel

    @Environment(\.palette) private var palette
    @State private var asksForAll = false

    private var pages: [DeletedPage] { (model.index.notebook?.deleted ?? []).sorted { $0.date > $1.date } }

    var body: some View {
        Group {
            if pages.isEmpty {
                ContentUnavailableView(L("No Deleted Pages"), systemImage: "trash")
            } else {
                list
            }
        }
        .navigationTitle(L("Deleted Pages"))
        .toolbar {
            if !pages.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("Delete All…"), role: .destructive) { asksForAll = true }
                }
            }
        }
        .alert(L("Delete these pages for good?"), isPresented: $asksForAll) {
            Button(L("Delete"), role: .destructive) { model.dropDeletedPages(Set(pages.map(\.id))) }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("What is written on them is gone then. This can't be undone.", bundle: .module)
        }
    }

    private var list: some View {
        List {
            Section {
                ForEach(pages) { page in
                    HStack(spacing: AmgiSpacing.lg) {
                        DeletedPagePicture(model: model, page: page)
                        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                            Text("Page \(page.number + 1)", bundle: .module)
                                .amgiFont(.body)
                                .foregroundStyle(palette.textPrimary)
                            Text(page.date, format: .relative(presentation: .named))
                                .amgiFont(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer(minLength: AmgiSpacing.md)
                        Button(L("Put Back")) { model.restorePages([page.id]) }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("pages.putBack")
                    }
                }
                .groupedRows()
            } footer: {
                Text("After \(DeletedPage.days) days a deleted page is gone for good.", bundle: .module)
            }
        }
        .groupedPage()
    }
}

private struct DeletedPagePicture: View {
    let model: DocumentModel
    let page: DeletedPage

    @Environment(\.palette) private var palette
    @State private var picture: UIImage?

    var body: some View {
        palette.surface
            .overlay(alignment: .top) {
                if let picture { Image(uiImage: picture).resizable().scaledToFill() }
            }
            .frame(width: 74, height: 104)
            .clipShape(.rect(cornerRadius: AmgiRadius.small))
            .overlay { RoundedRectangle(cornerRadius: AmgiRadius.small).strokeBorder(palette.border, lineWidth: 1) }
            .accessibilityHidden(true)
            .task(id: page.id) { picture = await model.thumbnail(of: page.page, pixels: 220) }
    }
}
