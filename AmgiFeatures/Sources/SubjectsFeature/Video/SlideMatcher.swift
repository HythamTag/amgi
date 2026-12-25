//
//  SlideMatcher.swift
//  SubjectsFeature
//

import Foundation

/// Finds out which page a video shows at which time, from small grey pictures
/// of both. A lecture shows its slides, mostly with black bars around them and
/// sometimes with red ink on top.
struct SlideMatcher: Sendable {
    /// A small grey picture, row by row.
    struct Picture: Sendable {
        static let width = 160
        static let height = 90

        let bytes: [UInt8]

        init?(_ bytes: [UInt8]) {
            guard bytes.count == Self.width * Self.height else { return nil }
            self.bytes = bytes
        }
    }

    /// A page is on screen from this second on. `nil` is no page of this
    /// document: a camera, a film, another lecture.
    struct Moment: Codable, Equatable, Sendable {
        var time: Double
        var page: Int?
    }

    private static let columns = 48
    private static let rows = 27
    /// So much must be the same before it counts as a page.
    private static let same: Float = 0.42
    private static let margin: Float = 0.12
    /// What a jump costs against staying: a slide does not flicker.
    private static let change: Float = 0.6
    private static let next: Float = 0.2

    private let pages: [[Float]]

    init(pages: [Picture]) {
        self.pages = pages.map { Self.shape(of: $0, in: 0..<Picture.width, 0..<Picture.height) ?? [] }
    }

    /// - Parameter frames: in the order of their times.
    func moments(_ frames: [(time: Double, picture: Picture)]) -> [Moment] {
        guard !frames.isEmpty, !pages.isEmpty else { return [] }
        // The way through all pictures with the best sum; the last state is
        // "no page".
        let none = pages.count
        var best = [Float](repeating: 0, count: none + 1)
        var from: [[Int32]] = []
        from.reserveCapacity(frames.count)
        for frame in frames {
            let scores = scores(of: frame.picture)
            let top = best.indices.max { best[$0] < best[$1] } ?? 0
            var new = best, came = [Int32](repeating: 0, count: none + 1)
            for state in best.indices {
                var value = best[state], origin = state
                if best[top] - Self.change > value { (value, origin) = (best[top] - Self.change, top) }
                if state > 0, state < none, best[state - 1] - Self.next > value { (value, origin) = (best[state - 1] - Self.next, state - 1) }
                new[state] = value + scores[state]
                came[state] = Int32(origin)
            }
            // Numbers stay small in a long lecture.
            let highest = new.max() ?? 0
            best = new.map { $0 - highest }
            from.append(came)
        }
        var state = best.indices.max { best[$0] < best[$1] } ?? 0
        var way = [Int](repeating: 0, count: frames.count)
        for index in frames.indices.reversed() {
            way[index] = state
            state = Int(from[index][state])
        }
        var moments: [Moment] = []
        for (index, state) in way.enumerated() {
            let page = state == none ? nil : state
            if moments.isEmpty || moments.last?.page != page { moments.append(Moment(time: frames[index].time, page: page)) }
        }
        return moments
    }

    /// How well every page fits, and at the end what "no page" is worth.
    private func scores(of picture: Picture) -> [Float] {
        guard let (columns, rows) = Self.slide(in: picture), let shape = Self.shape(of: picture, in: columns, rows) else {
            return [Float](repeating: 0, count: pages.count) + [Self.same]
        }
        let scores = pages.map { page in
            guard page.count == shape.count else { return Float.zero }
            var sum: Float = 0
            for index in shape.indices { sum += shape[index] * page[index] }
            return max(sum, 0)
        }
        // The right page stands out. When another one far away fits nearly as
        // well, what is on screen is no page of this document. Neighbours can
        // be one slide that grows.
        let best = scores.indices.max { scores[$0] < scores[$1] } ?? 0
        let other = scores.indices.filter { abs($0 - best) > 2 }.map { scores[$0] }.max() ?? 0
        return scores + [max(Self.same, other + Self.margin)]
    }

    /// Without the dark bars around it. `nil` when nothing light is large
    /// enough to be a slide.
    static func slide(in picture: Picture) -> (columns: Range<Int>, rows: Range<Int>)? {
        let width = Picture.width, height = Picture.height
        var byColumn = [Int](repeating: 0, count: width), byRow = [Int](repeating: 0, count: height)
        for y in 0..<height {
            for x in 0..<width where picture.bytes[y * width + x] > 110 {
                byColumn[x] += 1
                byRow[y] += 1
            }
        }
        guard let left = byColumn.firstIndex(where: { $0 * 3 > height }), let right = byColumn.lastIndex(where: { $0 * 3 > height }),
              let top = byRow.firstIndex(where: { $0 * 3 > width }), let bottom = byRow.lastIndex(where: { $0 * 3 > width }),
              (right - left) * 5 > width * 2, (bottom - top) * 2 > height
        else { return nil }
        // The edge itself is half slide and half bar.
        return (
            (left > 0 ? left + 1 : 0)..<(right < width - 1 ? right : width), (top > 0 ? top + 1 : 0)..<(bottom < height - 1 ? bottom : height)
        )
    }

    /// The dark and light of a part of a picture, always in the same size and
    /// strength. `nil` when it is all one grey.
    private static func shape(of picture: Picture, in columns: Range<Int>, _ rows: Range<Int>) -> [Float]? {
        var cells = [Float](repeating: 0, count: Self.columns * Self.rows)
        let stepX = Float(columns.count) / Float(Self.columns), stepY = Float(rows.count) / Float(Self.rows)
        for row in 0..<Self.rows {
            for column in 0..<Self.columns {
                cells[row * Self.columns + column] = mean(
                    of: picture, x: Float(columns.lowerBound) + Float(column) * stepX, y: Float(rows.lowerBound) + Float(row) * stepY,
                    width: stepX, height: stepY
                )
            }
        }
        cells = blurred(cells)
        let middle = cells.reduce(0, +) / Float(cells.count)
        cells = cells.map { $0 - middle }
        let strength = cells.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard strength > 30 else { return nil }
        return cells.map { $0 / strength }
    }

    /// A slide in a video is never exactly where it is on its page.
    private static func blurred(_ cells: [Float]) -> [Float] {
        var new = cells
        for row in 0..<rows {
            for column in 0..<columns {
                var sum: Float = 0, count: Float = 0
                for y in max(row - 1, 0)...min(row + 1, rows - 1) {
                    for x in max(column - 1, 0)...min(column + 1, columns - 1) {
                        sum += cells[y * columns + x]
                        count += 1
                    }
                }
                new[row * columns + column] = sum / count
            }
        }
        return new
    }

    private static func mean(of picture: Picture, x: Float, y: Float, width: Float, height: Float) -> Float {
        var sum: Float = 0, area: Float = 0
        var top = y
        while top < y + height - 0.001 {
            let bottom = min(top.rounded(.down) + 1, y + height), line = min(Int(top), Picture.height - 1)
            var left = x
            while left < x + width - 0.001 {
                let right = min(left.rounded(.down) + 1, x + width), part = (bottom - top) * (right - left)
                sum += Float(picture.bytes[line * Picture.width + min(Int(left), Picture.width - 1)]) * part
                area += part
                left = right
            }
            top = bottom
        }
        return area > 0 ? sum / area : 0
    }
}

extension [SlideMatcher.Moment] {
    /// What is on screen at that second.
    func page(at time: Double) -> Int? { last { $0.time <= time }?.page }

    /// When a page comes for the first time.
    func start(of page: Int) -> Double? { first { $0.page == page }?.time }
}
