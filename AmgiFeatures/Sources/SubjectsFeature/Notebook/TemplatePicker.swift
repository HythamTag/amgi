//
//  TemplatePicker.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme
import UIKit

/// Pages with a frame that is already there: the usual ones and own ones.
struct TemplatePicker: View {
    private enum Choice: Hashable {
        case plain
        case made(PageTemplate)
        case own(URL)
    }

    let model: DocumentModel
    let page: Int
    /// Its colour and distance also hold for the template.
    let paper: Paper
    let onDone: () -> Void
    let onError: (any Error) -> Void

    @Environment(\.palette) private var palette
    @State private var choice: Choice?
    @State private var own: [URL] = []
    @State private var source: PageSource?
    @State private var isNaming = false
    @State private var name = ""
    @State private var deleted: URL?

    private let files = TemplateFiles()

    private var hasTemplate: Bool { paper.template != nil }

    var body: some View {
        VStack(spacing: AmgiSpacing.lg) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: AmgiSpacing.md, alignment: .top)], spacing: AmgiSpacing.md) {
                    if hasTemplate {
                        tile(L("No Template"), .plain) { PaperPreview(paper: plain, part: 1) }
                    }
                    ForEach(PageTemplate.allCases) { template in
                        tile(template.label, .made(template)) {
                            PaperPreview(paper: .made(for: template, like: paper), part: 1)
                        }
                        .accessibilityIdentifier("paper.template.\(template.rawValue)")
                    }
                    ForEach(own, id: \.self) { template in
                        tile(template.deletingPathExtension().lastPathComponent, .own(template)) {
                            OwnTemplatePicture(template: template)
                        }
                        .contextMenu { deleteButton(template) }
                        .overlay(alignment: .topTrailing) {
                            MoreMenu(for: template.deletingPathExtension().lastPathComponent) { deleteButton(template) }
                        }
                    }
                    addTile
                }
                .padding(2)
            }
            HStack(spacing: AmgiSpacing.md) {
                Button(L("Change This Page")) { use { change($0) } }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("paper.template.change")
                Button(L("Add as a New Page")) { use { add($0) } }
                    .buttonStyle(.amgiProminent)
                    .accessibilityIdentifier("paper.template.add")
            }
            .disabled(choice == nil)
        }
        .onAppear { own = files.all() }
        .pageImporter($source, onPick: save, onError: onError)
        .alert(L("Name of the Template"), isPresented: $isNaming) {
            TextField(L("Name"), text: $name)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Save")) { Task { await savePage() } }
        }
        .alert(
            L("Delete “\(deleted?.deletingPathExtension().lastPathComponent ?? "")”?"),
            isPresented: Binding(get: { deleted != nil }, set: { if !$0 { deleted = nil } }),
            presenting: deleted
        ) { template in
            Button(L("Delete"), role: .destructive) { delete(template) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("Pages that use this template stay as they are.", bundle: .module)
        }
    }

    // MARK: Tiles

    private func deleteButton(_ template: URL) -> some View {
        Button(L("Delete…"), systemImage: "trash", role: .destructive) { deleted = template }
    }

    private func tile(_ title: String, _ value: Choice, @ViewBuilder picture: () -> some View) -> some View {
        PaperTile(title: title, isChosen: choice == value, height: 140, action: { choice = value }, picture: picture)
    }

    /// A template of one's own, made from this page or from outside.
    private var addTile: some View {
        Menu {
            Button(L("Save My Page as a Template…"), systemImage: "square.and.arrow.down") {
                name = ""
                isNaming = true
            }
            Section { PageSourceButtons { source = $0 } }
        } label: {
            VStack(spacing: AmgiSpacing.xs) {
                Image(systemName: "plus")
                    .amgiFont(.sectionHeading)
                    .frame(maxWidth: .infinity)
                    .frame(height: 140)
                    .overlay {
                        RoundedRectangle(cornerRadius: AmgiRadius.small)
                            .strokeBorder(palette.border, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    }
                Text("Own Template", bundle: .module)
                    .amgiFont(.caption)
            }
            .foregroundStyle(palette.accent)
            .contentShape(.rect)
        }
        .accessibilityIdentifier("paper.template.own")
    }

    // MARK: Use

    private var plain: Paper {
        var plain = paper
        plain.template = nil
        return plain
    }

    private func use(_ action: ([NotebookPage]) -> Void) {
        guard let choice else { return }
        do {
            switch choice {
            case .plain: action([NotebookPage(paper: plain)])
            case .made(let template): action([NotebookPage(paper: .made(for: template, like: paper))])
            case .own(let url): action(try model.folder.addPages(from: url, paper: paper))
            }
            onDone()
        } catch {
            onError(error)
        }
    }

    private func change(_ pages: [NotebookPage]) {
        if let new = pages.first { model.setPrint(new, on: page) }
    }

    private func add(_ pages: [NotebookPage]) { model.addPages(pages, after: page) }

    // MARK: Own templates

    private func save(_ picked: [PickedPage]) {
        do {
            for one in picked { choice = .own(try files.add(one.data, name: one.name)) }
        } catch {
            onError(error)
        }
        own = files.all()
    }

    private func savePage() async {
        do {
            // Only the page, without the derivations that follow it in a PDF.
            var job = model.makeExport(of: [page])
            job.pages = Array(job.pages.prefix(1))
            let file = try await job.file()
            choice = .own(try files.add(try Data(contentsOf: file), name: name))
        } catch {
            onError(error)
        }
        own = files.all()
    }

    private func delete(_ template: URL) {
        do {
            try files.delete(template)
            if choice == .own(template) { choice = nil }
        } catch {
            onError(error)
        }
        own = files.all()
    }
}

private struct OwnTemplatePicture: View {
    let template: URL

    @Environment(\.palette) private var palette
    @State private var picture: UIImage?

    var body: some View {
        palette.surface
            .overlay(alignment: .top) {
                if let picture { Image(uiImage: picture).resizable().scaledToFill() }
            }
            .clipped()
            .task(id: template) {
                picture = await PageRenderer(isForTile: true).firstPage(of: template, pixels: 300)
            }
    }
}
