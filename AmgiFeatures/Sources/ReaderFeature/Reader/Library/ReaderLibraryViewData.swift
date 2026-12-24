//
//  ReaderLibraryViewData.swift
//  ReaderFeature
//
//  Created by Vladimir Gusev on 17.05.2026.
//

import Reader
import UI
import Foundation

struct ReaderLibraryViewData: Equatable {
    var continueReading: [ContinueReadingItem]
    var allBooks: [BookCellItem]
    var hasAnkiConfig: Bool
}

struct ContinueReadingItem: Identifiable, Equatable {
    let id: String
    let title: String
    let surname: String?
    let progress: Double
    let updatedAt: Date
    let coverArt: CoverArtSource
}

struct BookCellItem: Identifiable, Equatable {
    let id: String
    let title: String
    let author: String?
    let surname: String?
    let coverArt: CoverArtSource
}

enum CoverArtSource: Equatable {
    case epub(localFileURL: URL?)
    case anki(filePath: String?)
    case none
}

enum ReaderLibraryViewDataBuilder {
    private static let continueReadingLimit = 6

    static func build(
        books: [ReaderBook],
        progressFor: (String) -> ReaderSavedProgress?,
        epubCoverURLFor: (String) -> URL?,
        searchText: String,
        sortMode: BookshelfSortMode,
        hasAnkiConfig: Bool
    ) -> ReaderLibraryViewData {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [ReaderBook] = query.isEmpty ? books : books.filter { book in
            book.title.localizedCaseInsensitiveContains(query)
                || (book.author?.localizedCaseInsensitiveContains(query) ?? false)
        }

        // Two decks can hold the same book.
        let progressByID: [String: ReaderSavedProgress] = Dictionary(
            filtered.compactMap { book in progressFor(book.id).map { (book.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )

        let continueReading: [ContinueReadingItem] = Array(
            filtered.compactMap { book -> ContinueReadingItem? in
                let fraction = book.fractionRead(progressByID[book.id])
                guard let p = progressByID[book.id], fraction > 0, fraction < 0.995 else {
                    return nil
                }
                return ContinueReadingItem(
                    id: book.id,
                    title: book.title,
                    surname: BookMetaFormatters.surname(from: book.author),
                    progress: fraction,
                    updatedAt: p.updatedAt,
                    coverArt: coverArt(for: book, epubCoverURLFor: epubCoverURLFor)
                )
            }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(Self.continueReadingLimit)
        )

        let allBooks: [BookCellItem] = filtered
            .sorted { lhs, rhs in
                switch sortMode {
                case .recent:
                    let lhsDate = progressByID[lhs.id]?.updatedAt ?? .distantPast
                    let rhsDate = progressByID[rhs.id]?.updatedAt ?? .distantPast
                    if lhsDate != rhsDate { return lhsDate > rhsDate }
                case .progress:
                    let lhsProgress = lhs.fractionRead(progressByID[lhs.id])
                    let rhsProgress = rhs.fractionRead(progressByID[rhs.id])
                    if lhsProgress != rhsProgress { return lhsProgress > rhsProgress }
                case .title:
                    break
                }
                let cmp = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return lhs.id < rhs.id
            }
            .map { book in
                BookCellItem(
                    id: book.id,
                    title: book.title,
                    author: book.author,
                    surname: BookMetaFormatters.surname(from: book.author),
                    coverArt: coverArt(for: book, epubCoverURLFor: epubCoverURLFor)
                )
            }

        return ReaderLibraryViewData(
            continueReading: continueReading,
            allBooks: allBooks,
            hasAnkiConfig: hasAnkiConfig
        )
    }
}

private extension ReaderLibraryViewDataBuilder {
    static func coverArt(
        for book: ReaderBook,
        epubCoverURLFor: (String) -> URL?
    ) -> CoverArtSource {
        switch book.source {
        case .ankiDeck:
            return .anki(filePath: book.coverImagePath)
        case .epub:
            return .epub(localFileURL: epubCoverURLFor(book.id))
        }
    }
}
