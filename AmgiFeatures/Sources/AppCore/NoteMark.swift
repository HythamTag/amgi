import Foundation

public enum NoteMark {
    public static let tag = "marked"

    public static func isMarked(tags: String) -> Bool {
        tags.split(separator: " ").contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }
}
