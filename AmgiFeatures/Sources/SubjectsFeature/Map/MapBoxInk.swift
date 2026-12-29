//
//  MapBoxInk.swift
//  SubjectsFeature
//

import CoreGraphics

/// Where the lines that someone wrote in a box belong. A box needs no name, so
/// everything is content, unless the first line stands apart from the rest. What
/// is written over its typed content is only a note there, and stays as it is.
struct MapBoxInk: Equatable {
    struct Sorted: Equatable {
        /// Which of the lines are its name.
        var name: [Int] = []
        /// They stand in front of the name that is there.
        var isBefore = false
        /// They go on beside the last line of its content.
        var beside: [Int] = []
        var content: [Int] = []
        /// A line that only parts the name from the rest.
        var divider: Int?

        var isEmpty: Bool { name.isEmpty && beside.isEmpty && content.isEmpty }
        var all: [Int] { name + beside + content + [divider].compactMap(\.self) }

        /// For lines that were only some of them.
        func numbered(_ numbers: [Int]) -> Sorted {
            Sorted(name: name.map { numbers[$0] }, isBefore: isBefore, beside: beside.map { numbers[$0] }, content: content.map { numbers[$0] }, divider: divider.map { numbers[$0] })
        }
    }

    var size: CGSize
    /// How high the bar for its name is. Zero without one.
    var bar: CGFloat
    var hasName: Bool
    /// Where its name begins and ends, when it has one line.
    var nameEnds: ClosedRange<CGFloat>?
    /// Where its content ends.
    var end: CGFloat
    var beside: CGRect?

    /// - Parameter lines: around each line, from the corner of the box, from
    ///   top to bottom.
    func sorted(_ lines: [CGRect]) -> Sorted {
        var sorted = Sorted(), bar = bar
        if !hasName, let number = divider(in: lines) {
            sorted.divider = number
            bar = lines[number].midY
        } else if !hasName, bar == 0, end <= 0, let place = gap(in: lines) {
            bar = place
        }
        let isOnlyName = bar >= size.height - 1
        for (number, line) in lines.enumerated() where number != sorted.divider {
            let middle = CGPoint(x: line.midX, y: line.midY)
            // In a low box the first line is the name.
            if !hasName, middle.y < bar, !isOnlyName || sorted.name.isEmpty {
                sorted.name.append(number)
            } else if hasName, middle.y < bar, let nameEnds, line.minX > nameEnds.upperBound - 6 {
                sorted.name.append(number)
            } else if hasName, middle.y < bar, let nameEnds, line.maxX < nameEnds.lowerBound + 6 {
                // A name in the middle has room in front of it too.
                sorted.name.append(number)
                sorted.isBefore = true
            } else if let beside, middle.y > beside.minY - 8, middle.y < beside.maxY + 8, line.minX > beside.minX - 6 {
                // Also over the edge of the box, when that line was full.
                sorted.beside.append(number)
            } else if (isOnlyName && !hasName) || middle.y >= max(end, bar) - 6 {
                sorted.content.append(number)
            }
        }
        return sorted
    }

    /// A flat line below the name: from side to side, or as long as the name.
    private func divider(in lines: [CGRect]) -> Int? {
        lines.firstIndex { line in
            guard line.width >= 40, line.height <= max(line.width * 0.08, 8), line.midY >= 24, line.midY <= max(bar * 1.6, size.height * 0.45) else { return false }
            let above = lines.filter { $0.midY < line.midY - 8 }
            guard let left = above.map(\.minX).min(), let right = above.map(\.maxX).max(), above.count < 3 else { return false }
            return line.width >= min(size.width * 0.7, (right - left) * 0.8)
        }
    }

    /// The middle of the room below the first line, when that is much more than
    /// between the others.
    private func gap(in lines: [CGRect]) -> CGFloat? {
        let rows = lines.sorted { $0.minY < $1.minY }
        guard rows.count > 1, rows[0].midY < size.height * 0.5 else { return nil }
        let gaps = zip(rows, rows.dropFirst()).map { $1.minY - $0.maxY }, high = max(rows[0].height, 16)
        guard gaps[0] >= high * 1.2, gaps.dropFirst().allSatisfy({ gaps[0] >= $0 * 1.6 }) else { return nil }
        return rows[0].maxY + gaps[0] / 2
    }
}
