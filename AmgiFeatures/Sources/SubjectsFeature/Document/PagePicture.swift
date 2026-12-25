//
//  PagePicture.swift
//  SubjectsFeature
//

import AnkiBackend
import Foundation
import PDFKit
import UIKit

/// The first page of a PDF as a picture, large enough to read all of it.
enum PagePicture {
    /// About 80 MB while it is made.
    private static let mostPixels: CGFloat = 20_000_000

    static func file(from pdf: URL) async throws -> URL {
        try await backendOffload {
            let name = pdf.deletingPathExtension().lastPathComponent
            guard let page = PDFDocument(url: pdf)?.page(at: 0) else { throw SubjectFileError.unreadable(name) }
            let size = page.shownSize
            guard size.width > 0, size.height > 0 else { throw SubjectFileError.unreadable(name) }
            let scale = min((mostPixels / (size.width * size.height)).squareRoot(), 3)
            let picture = page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .cropBox)
            guard let data = picture.pngData() else { throw SubjectFileError.noPicture(name) }
            let url = URL.temporaryDirectory.appending(path: "\(name).png")
            try data.write(to: url, options: .atomic)
            return url
        }
    }
}
