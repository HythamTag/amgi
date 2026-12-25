//
//  MapBoxInk.swift
//  SubjectsFeature
//

import CoreGraphics

/// Where the lines that someone wrote in a box belong. What is written over
/// its typed content is only a note there, and stays as it is.
struct MapBoxInk: Equatable {
    struct Sorted: Equatable {
        /// Which of the lines are its name.
        var name: [Int] = []
        /// They go on beside the last line of its content.
        var beside: [Int] = []
        var content: [Int] = []
        /// A line that only parts the name from the rest.
        var divider: Int?

        var isEmpty: Bool { name.isEmpty && beside.isEmpty && content.isEmpty }
        var all: [Int] { name + beside + content + [divider].compactMap(\.self) }
    }

    var size: CGSize
    /// How high the bar for its name is.
    var bar: CGFloat
    var hasName: Bool
    /// Where its name ends, when it has one line.
    var nameEnd: CGFloat?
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
        }
        let isOnlyName = bar >= size.height - 1
        for (number, line) in lines.enumerated() where number != sorted.divider {
            let middle = CGPoint(x: line.midX, y: line.midY)
            // In a low box the first line is the name.
            if !hasName, middle.y < bar, !isOnlyName || sorted.name.isEmpty {
                sorted.name.append(number)
            } else if hasName, middle.y < bar, let nameEnd, line.minX > nameEnd - 6 {
                sorted.name.append(number)
            } else if let beside, beside.insetBy(dx: 0, dy: -8).contains(middle), line.minX > beside.minX - 6 {
                sorted.beside.append(number)
            } else if (isOnlyName && !hasName) || middle.y >= max(end, bar) - 6 {
                sorted.content.append(number)
            }
        }
        return sorted
    }

    /// From side to side, with the name above it.
    private func divider(in lines: [CGRect]) -> Int? {
        lines.firstIndex { line in
            line.width >= size.width * 0.7 && line.height <= max(line.width * 0.08, 8) && line.midY >= 24 && line.midY <= max(bar * 1.6, size.height * 0.45)
                && lines.contains { $0.midY < line.midY - 8 && $0.width < size.width }
        }
    }
}
