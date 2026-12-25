//
//  CardPicture.swift
//  BrowseFeature
//

import AnkiClients
import Foundation
import Theme
#if canImport(UIKit)
import UIKit
#endif

/// Puts a picture into the media of the collection.
enum CardPicture {
    struct NotAPicture: LocalizedError {
        var errorDescription: String? { L("This file is not a picture.") }
    }

    /// Bigger files are made smaller, so that syncing stays quick.
    static let maxBytes = 1_500_000

    /// - Returns: the name to use in a field.
    static func save(_ data: Data, to media: MediaClient) async throws -> String {
        var data = data
        var kind = fileExtension(of: data)
        #if canImport(UIKit)
        if kind == nil || (data.count > maxBytes && kind != "gif") {
            guard let image = UIImage(data: data),
                  let smaller = await AddImageOcclusionModel.fittedForStorage(image).1 else { throw NotAPicture() }
            data = smaller
            kind = "jpg"
        }
        #endif
        guard let kind else { throw NotAPicture() }
        let name = "amgi-\(UUID().uuidString.lowercased()).\(kind)"
        try await media.save(data, name)
        return name
    }

    /// The kinds that every Anki app shows, read from the first bytes. HEIC
    /// is not one of them.
    static func fileExtension(of data: Data) -> String? {
        let head = [UInt8](data.prefix(12))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        if head.starts(with: Array("GIF8".utf8)) { return "gif" }
        if head.starts(with: Array("RIFF".utf8)), head.dropFirst(8).starts(with: Array("WEBP".utf8)) { return "webp" }
        return nil
    }
}
