//
//  NoteSortOrder.swift
//  AnkiKit
//

/// How the engine orders a note search. The engine sorts the whole result, so
/// a screen can show it page by page without rows changing places.
public enum NoteSortOrder: String, Sendable, Hashable, CaseIterable {
    case modified
    case created
    case sortField
    case notetype

    /// Name of the engine's browser column.
    package var column: String {
        switch self {
        case .modified: "noteMod"
        case .created: "noteCrt"
        case .sortField: "noteFld"
        case .notetype: "note"
        }
    }

    /// Dates run from new to old, names from A to Z.
    package var isReversed: Bool {
        switch self {
        case .modified, .created: true
        case .sortField, .notetype: false
        }
    }
}
