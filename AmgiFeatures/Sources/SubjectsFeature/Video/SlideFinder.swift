//
//  SlideFinder.swift
//  SubjectsFeature
//

import AVFoundation
import CoreGraphics
import Foundation
import PDFKit
import UIKit

/// Looks through a video for the pages of a document.
enum SlideFinder {
    /// Seconds between two looks. Nobody shows a slide for less.
    private static let step = 5.0

    /// - Returns: `nil` when the video or the document can't be read.
    @concurrent
    static func moments(
        in video: URL, of document: URL, progress: @escaping @Sendable (Double) -> Void
    ) async -> [SlideMatcher.Moment]? {
        let pages = await pictures(of: document)
        guard !pages.isEmpty, !Task.isCancelled else { return nil }
        let asset = AVURLAsset(url: video)
        guard let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0 else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        // A video has whole pictures only every few seconds. Taking those
        // makes it ten times as fast. Never a later one: two looks could then
        // be ten seconds apart, and a short slide between them is missed.
        generator.requestedTimeToleranceBefore = CMTime(seconds: step, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = .zero
        let times = stride(from: 0, to: length, by: step).map { CMTime(seconds: $0, preferredTimescale: 600) }
        var frames: [(time: Double, picture: SlideMatcher.Picture)] = [], done = 0
        for await result in generator.images(for: times) {
            guard !Task.isCancelled else { return nil }
            done += 1
            if done.isMultiple(of: 20) { progress(Double(done) / Double(times.count)) }
            guard case .success(_, let image, let actual) = result, let picture = small(image) else { continue }
            if frames.last?.time != actual.seconds { frames.append((actual.seconds, picture)) }
        }
        guard !frames.isEmpty else { return nil }
        return SlideMatcher(pages: pages).moments(frames.sorted { $0.time < $1.time })
    }

    /// One for every page, also when a page can't be drawn: the numbers have
    /// to stay right.
    private static func pictures(of document: URL) async -> [SlideMatcher.Picture] {
        let count = PDFDocument.readable(document)?.pageCount ?? 0, renderer = PageRenderer()
        var pictures: [SlideMatcher.Picture] = []
        for page in 0..<count {
            let image = await renderer.page(page, of: document, pixels: 480)?.cgImage
            guard let picture = image.flatMap(small) ?? SlideMatcher.Picture([UInt8](repeating: 0, count: SlideMatcher.Picture.width * SlideMatcher.Picture.height)) else { continue }
            pictures.append(picture)
        }
        return pictures
    }

    private static func small(_ image: CGImage) -> SlideMatcher.Picture? {
        let width = SlideMatcher.Picture.width, height = SlideMatcher.Picture.height
        guard let context = unsafe CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let made = context.makeImage(), let data = made.dataProvider?.data as Data? else { return nil }
        let bytes = [UInt8](data), row = made.bytesPerRow
        guard bytes.count >= row * (height - 1) + width else { return nil }
        return SlideMatcher.Picture((0..<height).flatMap { bytes[$0 * row..<$0 * row + width] })
    }
}
