//
//  PagesGrid.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme
import UI
import UIKit

/// All pages as small pictures. In a notebook they can be moved, copied and
/// deleted here.
struct PagesGrid: View {
    let model: DocumentModel
    var onlyBookmarks = false
    let onOpen: (Int) -> Void

    @Environment(\.palette) private var palette
    @State private var isSelecting = false
    @State private var selection: Set<Int> = []
    @State private var deleted: Set<UUID> = []
    @State private var message: String?
    @State private var shared: SharedFile?
    @State private var error: String?

    private var shown: [Int] {
        (0..<model.pageCount).filter { !onlyBookmarks || model.index.bookmarks.contains($0) }
    }

    var body: some View {
        Group {
            if shown.isEmpty { noBookmarks } else { grid }
        }
        .toolbar { toolbar }
        .overlay(alignment: .bottom) {
            FeedbackToast(feedback: message, onUndo: deleted.isEmpty ? nil : { undoDelete() }, onDismiss: { message = nil })
        }
        .animation(AmgiMotion.momentum, value: message)
        .task(id: message) {
            guard message != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { message = nil }
        }
        .sheet(item: $shared) { ShareSheet(items: [$0.url]) }
        .subjectError($error)
    }

    private var noBookmarks: some View {
        ContentUnavailableView {
            Label(L("No Bookmarks"), systemImage: "bookmark")
        } description: {
            Text("Hold a page and choose “Bookmark”, or use the menu of the open page.", bundle: .module)
        }
    }

    private var grid: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: AmgiSpacing.xl) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: AmgiSpacing.lg)], spacing: AmgiSpacing.lg) {
                        ForEach(shown, id: \.self) { page in
                            tile(page).id(page)
                        }
                        if model.isNotebook, !onlyBookmarks, !isSelecting { newPage }
                    }
                    if model.isNotebook, !onlyBookmarks { footer }
                }
                .padding(AmgiSpacing.lg)
            }
            .onAppear { reader.scrollTo(model.currentPage, anchor: .center) }
        }
    }

    // MARK: Pages

    @ViewBuilder
    private func tile(_ page: Int) -> some View {
        let button = Button { tap(page) } label: {
            PageThumbnail(
                model: model, page: page, isCurrent: !isSelecting && page == model.currentPage,
                isSelected: isSelecting ? selection.contains(page) : nil
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pages.page.\(page + 1)")
        .contextMenu { if !isSelecting { menu(for: page) } }

        if model.isNotebook, !onlyBookmarks {
            button
                .draggable(PageDrag.text(for: model.key(of: page)))
                .dropDestination(for: String.self) { items, _ in drop(items, on: page) }
        } else {
            button
        }
    }

    private func tap(_ page: Int) {
        guard isSelecting else { return onOpen(page) }
        if selection.remove(page) == nil { selection.insert(page) }
    }

    @ViewBuilder
    private func menu(for page: Int) -> some View {
        let isBookmarked = model.index.bookmarks.contains(page)
        Section {
            Button(isBookmarked ? L("Remove Bookmark") : L("Bookmark"), systemImage: isBookmarked ? "bookmark.slash" : "bookmark") {
                model.toggleBookmark(page)
            }
        }
        if model.isNotebook {
            Section {
                Button(L("New Page Behind It"), systemImage: "plus") { model.addPage(after: page) }
                Button(L("Copy"), systemImage: "plus.square.on.square") { model.copyPages([page]) }
                if page > 0 {
                    Button(L("Move to the Front"), systemImage: "arrow.up.to.line") { model.movePages([page], before: 0) }
                }
                if page < model.pageCount - 1 {
                    Button(L("Move to the End"), systemImage: "arrow.down.to.line") {
                        model.movePages([page], before: model.pageCount)
                    }
                }
            }
        }
        Section {
            Button(L("Save as a PDF…"), systemImage: "square.and.arrow.up") { Task { await share([page]) } }
            if model.isNotebook {
                Button(L("Delete"), systemImage: "trash", role: .destructive) { delete([page]) }
            }
        }
    }

    private var newPage: some View {
        Button { model.addPage(after: model.pageCount - 1) } label: {
            VStack(spacing: AmgiSpacing.sm) {
                VStack(spacing: AmgiSpacing.sm) {
                    Image(systemName: "plus").amgiFont(.sectionHeading)
                    Text("New Page", bundle: .module).amgiFont(.bodyEmphasis)
                }
                .foregroundStyle(palette.accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .aspectRatio(PaperLayout.pageWidth / NotebookPage.sheetHeight, contentMode: .fit)
                .overlay {
                    RoundedRectangle(cornerRadius: AmgiRadius.small)
                        .strokeBorder(palette.border, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                }
                // As high as the number below the other pages.
                Text(verbatim: " ").amgiFont(.caption)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("New Page"))
        .accessibilityIdentifier("pages.new")
    }

    @ViewBuilder
    private var footer: some View {
        VStack(spacing: AmgiSpacing.sm) {
            if model.pageCount > 1 {
                Text("Pull a page to another place, or hold it for more.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            if let deleted = model.index.notebook?.deleted, !deleted.isEmpty {
                NavigationLink {
                    DeletedPagesView(model: model)
                } label: {
                    Label(L("Deleted Pages (\(deleted.count))"), systemImage: "trash")
                        .amgiFont(.body)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("pages.deleted")
            }
        }
    }

    // MARK: Select

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button(isSelecting ? L("Done") : L("Select")) {
                isSelecting.toggle()
                selection = []
            }
            .disabled(shown.isEmpty)
            .accessibilityIdentifier("pages.select")
        }
        if isSelecting {
            ToolbarItemGroup(placement: .bottomBar) {
                Button(L("Save as a PDF…"), systemImage: "square.and.arrow.up") { Task { await share(selection) } }
                    .disabled(selection.isEmpty)
                Spacer()
                Text("\(selection.count) selected", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                if model.isNotebook {
                    Button(L("Copy"), systemImage: "plus.square.on.square") {
                        model.copyPages(selection)
                        selection = []
                    }
                    .disabled(selection.isEmpty)
                    Button(L("Delete"), systemImage: "trash", role: .destructive) { delete(selection) }
                        .disabled(selection.isEmpty)
                }
            }
        }
    }

    // MARK: Changes

    /// Pulled forward a page lands before the one it is dropped on, pulled
    /// backward behind it: in both cases it takes its place.
    private func drop(_ items: [String], on target: Int) -> Bool {
        guard let source = items.compactMap(PageDrag.id).first,
              let from = model.index.notebook?.pages.firstIndex(where: { $0.id == source }), from != target
        else { return false }
        let moved = isSelecting && selection.contains(from) ? selection : [from]
        model.movePages(moved, before: from < target ? target + 1 : target)
        selection = []
        return true
    }

    private func delete(_ pages: Set<Int>) {
        deleted = model.deletePages(pages)
        selection = []
        message = L("\(pages.count) pages deleted")
    }

    private func undoDelete() {
        model.restorePages(deleted)
        deleted = []
        message = nil
    }

    private func share(_ pages: Set<Int>) async {
        do {
            shared = SharedFile(url: try await model.export(pages))
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// What a page is while it is pulled: a word that only this app reads.
enum PageDrag {
    private static let prefix = "amgi-page:"

    static func text(for key: InkKey) -> String {
        guard case .sheet(let id) = key else { return "" }
        return prefix + id.uuidString
    }

    static func id(_ text: String) -> UUID? {
        text.hasPrefix(prefix) ? UUID(uuidString: String(text.dropFirst(prefix.count))) : nil
    }
}

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct PageThumbnail: View {
    let model: DocumentModel
    let page: Int
    let isCurrent: Bool
    /// `nil` while nothing can be selected.
    let isSelected: Bool?

    @Environment(\.palette) private var palette
    @State private var picture: UIImage?

    private var ratio: CGFloat {
        guard model.layout.slides.indices.contains(page) else { return 1 }
        let slide = model.layout.slides[page]
        return slide.width / min(max(slide.height, 1), NotebookPage.sheetHeight)
    }

    private var derivations: Int { model.index.derivations.filter { $0.page == page }.count }
    private var isBookmarked: Bool { model.index.bookmarks.contains(page) }

    private var label: String {
        var parts = [L("Page \(page + 1)")]
        if isBookmarked { parts.append(L("Bookmark")) }
        if derivations > 0 { parts.append(L("\(derivations) derivations")) }
        return parts.joined(separator: ", ")
    }

    /// Another picture when the page itself or its paper changed.
    private struct PictureKey: Equatable {
        let key: InkKey
        let look: PageLook?
    }

    private var pictureKey: PictureKey {
        PictureKey(key: model.key(of: page), look: model.layout.slides.indices.contains(page) ? model.look(of: page) : nil)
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
                    .strokeBorder(isFramed ? palette.accent : palette.border, lineWidth: isFramed ? 3 : 1)
            }
            .overlay(alignment: .bottomTrailing) {
                if let isSelected {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .amgiFont(.cardTitle)
                        .foregroundStyle(isSelected ? palette.accent : palette.textSecondary)
                        .background(palette.surfaceElevated, in: .circle)
                        .padding(AmgiSpacing.sm)
                }
            }
            HStack(spacing: AmgiSpacing.xs) {
                Text(verbatim: "\(page + 1)")
                    .amgiFont(isCurrent ? .captionBold : .caption, .monospacedDigits)
                if isBookmarked {
                    Image(systemName: "bookmark.fill")
                        .amgiFont(.caption)
                        .foregroundStyle(palette.danger)
                }
                if derivations > 0 {
                    Label {
                        Text(verbatim: "\(derivations)")
                    } icon: {
                        Image(systemName: "function")
                    }
                    .amgiFont(.caption, .monospacedDigits)
                }
            }
            .foregroundStyle(isCurrent ? palette.accent : palette.textSecondary)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isCurrent || isSelected == true ? .isSelected : [])
        .task(id: pictureKey) { picture = await model.thumbnail(of: page, pixels: 440) }
    }

    private var isFramed: Bool { isSelected ?? isCurrent }
}
