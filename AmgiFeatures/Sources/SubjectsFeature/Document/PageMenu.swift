//
//  PageMenu.swift
//  SubjectsFeature
//

import SwiftUI
import Theme

/// Everything that someone can do with the page on the screen, in one place.
struct PageMenu: View {
    /// Of two files the one that was touched last.
    let model: DocumentModel
    let onPaper: () -> Void
    let onSource: (PageSource) -> Void
    let onHide: () -> Void
    /// This page needs the space that someone wanted to take away.
    let onNeeded: (Int) -> Void
    let onDelete: () -> Void

    private var page: Int { model.currentPage }
    private var isNotebook: Bool { model.isNotebook }
    /// Not one that is printed in the file.
    private var isOwn: Bool { model.index.sheet(of: page) != nil }

    var body: some View {
        Section(model.hasCompany ? L("On “\(model.file.shortName)”") : L("Space to Write")) {
            if !isNotebook {
                // The same for all pages, or the slides would jump.
                side(.right, L("On the Right of All Pages"), symbol: "rectangle.righthalf.inset.filled", id: "page.space.right")
                side(.left, L("On the Left of All Pages"), symbol: "rectangle.lefthalf.inset.filled", id: "page.space.left")
            }
            Toggle(isOn: Binding(get: { model.isStretched(page) }, set: { model.setStretched(page, $0) })) {
                Label(isOwn ? L("Longer Page") : L("Below This Page"), systemImage: "rectangle.bottomhalf.inset.filled")
            }
            .accessibilityIdentifier("page.space.below")
        }
        Section {
            // In a PDF it lies behind the slide, and the file stays as it is.
            Button(isNotebook ? L("New Page") : L("New Page Behind This One"), systemImage: "plus") { model.addPage(after: page) }
                .accessibilityIdentifier("notebook.newPage")
            if isOwn { Button(L("Copy of This Page"), systemImage: "plus.square.on.square") { model.copyPages([page]) } }
            Menu(L("Page From"), systemImage: "square.and.arrow.down") { PageSourceButtons(onChoose: onSource) }
        }
        if model.hasSomething(on: page) {
            Section {
                Button(L("Choose Everything on It"), systemImage: "selection.pin.in.out") {
                    model.opensPickMenu = true
                    model.pickEverything(on: page)
                }
                .accessibilityIdentifier("page.everything")
            }
        }
        Section {
            if isOwn {
                Button(L("Paper…"), systemImage: "squareshape.split.3x3", action: onPaper)
                    .accessibilityIdentifier("notebook.paper")
            }
            let isMarked = model.index.bookmarks.contains(page)
            Button(isMarked ? L("Remove Bookmark") : L("Bookmark This Page"), systemImage: isMarked ? "bookmark.slash" : "bookmark") {
                model.toggleBookmark(page)
            }
            .accessibilityIdentifier("page.bookmark")
        }
        if isOwn {
            Section {
                Button(L("Delete This Page"), systemImage: "trash", role: .destructive, action: onDelete)
                    .accessibilityIdentifier("page.delete")
            }
        } else if model.canHide([page]) {
            Section {
                Button(L("Hide This Page"), systemImage: "eye.slash", action: onHide)
                    .accessibilityIdentifier("page.hide")
            }
        }
    }

    private func side(_ side: SidePaper.Side, _ title: String, symbol: String, id: String) -> some View {
        Toggle(isOn: Binding(get: { model.side[side] > 0 }, set: { isOn in
            var new = model.side
            new[side] = isOn ? SidePaper.usual : 0
            Task { if let page = await model.setSide(new) { onNeeded(page) } }
        })) { Label(title, systemImage: symbol) }
            .accessibilityIdentifier(id)
    }
}
