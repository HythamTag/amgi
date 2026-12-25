//
//  AnswerBook.swift
//  ReviewFeature
//

import AnkiKit
import AppCore
import Foundation
import PencilKit

/// What was written on a card before, and how it was rated.
struct EarlierAnswer: Identifiable, Hashable, Sendable {
    let url: URL
    let date: Date
    let rating: Rating

    var id: URL { url }
    func drawing() -> PKDrawing? { (try? Data(contentsOf: url)).flatMap { try? PKDrawing(data: $0) } }
}

/// Keeps the writing of the last answers, a small folder for each card. It
/// stays on this device.
struct AnswerBook: Sendable {
    /// For each card. Older ones go.
    static let limit = 12

    var folder: @Sendable () -> URL = {
        AccountStore.profileDirectory(for: ProfileScope.current()).appendingPathComponent("answers", isDirectory: true)
    }

    /// Newest first.
    func answers(of card: CardID) -> [EarlierAnswer] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(of: card), includingPropertiesForKeys: nil)) ?? []
        return files.compactMap(Self.answer).sorted { $0.date > $1.date }
    }

    @discardableResult
    func add(_ drawing: PKDrawing, on card: CardID, rating: Rating, date: Date = .now) throws -> EarlierAnswer {
        let folder = folder(of: card)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(Int((date.timeIntervalSince1970 * 1000).rounded()))-\(rating.rawValue).ink")
        try drawing.dataRepresentation().write(to: url, options: .atomic)
        for old in answers(of: card).dropFirst(Self.limit) { remove(old) }
        return EarlierAnswer(url: url, date: date, rating: rating)
    }

    func remove(_ answer: EarlierAnswer) {
        try? FileManager.default.removeItem(at: answer.url)
    }

    private func folder(of card: CardID) -> URL {
        folder().appendingPathComponent("\(card.rawValue)", isDirectory: true)
    }

    private static func answer(_ url: URL) -> EarlierAnswer? {
        let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-")
        guard url.pathExtension == "ink", parts.count == 2, let time = Double(parts[0]),
              let rating = Int16(parts[1]).flatMap(Rating.init(rawValue:)) else { return nil }
        return EarlierAnswer(url: url, date: Date(timeIntervalSince1970: time / 1000), rating: rating)
    }
}
