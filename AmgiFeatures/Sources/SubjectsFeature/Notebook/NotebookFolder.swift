//
//  NotebookFolder.swift
//  SubjectsFeature
//

import Foundation
import PDFKit
import UIKit

/// What a notebook needs besides the ink: its list of pages, and the PDFs that
/// are printed on some of them.
extension WritingFolder {
    func loadNotebook() -> WritingIndex {
        var index = loadPages()
        if url.pathExtension.lowercased() == SubjectFiles.mapExtension, index.map == nil, let board = index.notebook {
            index.map = MindMap(title: url.deletingPathExtension().lastPathComponent, on: board)
        }
        return index
    }

    /// Without a readable list the ink is still there: one page for each file,
    /// the oldest first.
    private func loadPages() -> WritingIndex {
        var index = loadIndex()
        let isBoard = [SubjectFiles.boardExtension, SubjectFiles.mapExtension].contains(url.pathExtension.lowercased())
        guard index.notebook?.pages.isEmpty != false else { return index }
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.creationDateKey])) ?? []
        let pages = files
            .compactMap { file -> (page: NotebookPage, date: Date)? in
                guard file.pathExtension == "ink", file.lastPathComponent.hasPrefix("sheet-"),
                      let id = UUID(uuidString: String(file.deletingPathExtension().lastPathComponent.dropFirst(6)))
                else { return nil }
                let date = try? file.resourceValues(forKeys: [.creationDateKey]).creationDate
                return (isBoard ? .board(id: id, paper: .board) : NotebookPage(id: id, paper: Paper()), date ?? .distantPast)
            }
            .sorted { $0.date < $1.date }
            .map(\.page)
        index.notebook = pages.isEmpty ? (isBoard ? .board() : .new()) : Notebook(pages: pages)
        return index
    }

    /// Deletes for good what was deleted a month ago.
    func dropOldPages(of index: inout WritingIndex, now: Date = .now) {
        guard let old = index.notebook?.deleted.filter({ $0.isOver(now) }), !old.isEmpty else { return }
        dropPages(Set(old.map(\.id)), of: &index)
    }

    /// Only pages that are in the list of the deleted ones.
    func dropPages(_ ids: Set<UUID>, of index: inout WritingIndex) {
        guard var notebook = index.notebook else { return }
        let gone = notebook.deleted.filter { ids.contains($0.id) }
        notebook.deleted.removeAll { ids.contains($0.id) }
        index.notebook = notebook
        // There is no way back from this.
        let folder = WritingFolder(url: url)
        // First the list: a file too many does no harm, a missing one does.
        guard (try? folder.save(index)) != nil else { return }
        history?.forget(Set(gone.map(\.id)), derivations: Set(gone.flatMap(\.derivations).map(\.id)))
        let left = index.usedFiles.union(history?.usedFiles ?? [])
        for page in gone {
            try? folder.save(nil, for: .sheet(page.id))
            for derivation in page.derivations { try? folder.save(nil, for: .derivation(derivation.id)) }
            for file in Set(page.items.flatMap(\.files) + [page.page.print?.file].compactMap(\.self)).subtracting(left) {
                try? FileManager.default.removeItem(at: url.appending(path: file))
            }
        }
    }

    // MARK: Printed pages

    /// One page for each page of a PDF, or one for a picture. The file is
    /// copied into the notebook, and the original stays where it is.
    func addPages(from source: URL, paper: Paper) throws -> [NotebookPage] {
        let isScoped = source.startAccessingSecurityScopedResource()
        defer { if isScoped { source.stopAccessingSecurityScopedResource() } }
        let name = source.deletingPathExtension().lastPathComponent
        guard let data = try? Data(contentsOf: source) else { throw SubjectFileError.unreadable(name) }
        return try addPages(from: data, name: name, paper: paper)
    }

    func addPages(from data: Data, name: String, paper: Paper) throws -> [NotebookPage] {
        guard let pdf = PrintedPages.pdf(from: data), let document = PDFDocument(data: pdf) else {
            throw SubjectFileError.unreadable(name)
        }
        guard !document.isLocked else { throw SubjectFileError.lockedPages(name) }
        guard document.pageCount > 0 else { throw SubjectFileError.unreadable(name) }
        let file = "print-\(UUID().uuidString).pdf"
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try pdf.write(to: url.appending(path: file), options: .atomic)
        return (0..<document.pageCount).map { number in
            let size = PaperLayout.slide(for: document.page(at: number)?.shownSize ?? .zero)
            return NotebookPage(paper: paper, print: NotebookPage.Print(file: file, page: number), height: size.height)
        }
    }
}

enum PrintedPages {
    /// Large enough for a scan of A4 in 300 dpi.
    private static let longestSide: CGFloat = 3600

    /// A PDF stays what it is, a picture becomes a PDF with one page.
    static func pdf(from data: Data) -> Data? {
        if data.prefix(1024).range(of: Data("%PDF".utf8)) != nil { return data }
        return UIImage(data: data).flatMap { pdf(from: [$0]) }
    }

    static func pdf(from pictures: [UIImage]) -> Data? {
        let pictures = pictures.filter { $0.size.width >= 1 && $0.size.height >= 1 }
        guard !pictures.isEmpty else { return nil }
        return UIGraphicsPDFRenderer(bounds: page(for: pictures[0])).pdfData { context in
            for picture in pictures {
                autoreleasepool {
                    let bounds = page(for: picture)
                    context.beginPage(withBounds: bounds, pageInfo: [:])
                    let small = shrunk(picture) ?? picture
                    // As JPEG: a photo would be ten times as large otherwise.
                    (small.jpegData(compressionQuality: 0.8).flatMap(UIImage.init(data:)) ?? small).draw(in: bounds)
                }
            }
        }
    }

    /// As wide as a sheet of A4, in points.
    private static func page(for picture: UIImage) -> CGRect {
        CGRect(x: 0, y: 0, width: 595, height: (595 * picture.size.height / picture.size.width).rounded())
    }

    private static func shrunk(_ picture: UIImage) -> UIImage? {
        let size = CGSize(width: picture.size.width * picture.scale, height: picture.size.height * picture.scale)
        let factor = longestSide / max(size.width, size.height)
        guard factor < 1 else { return nil }
        return picture.preparingThumbnail(of: CGSize(width: size.width * factor, height: size.height * factor))
    }
}
