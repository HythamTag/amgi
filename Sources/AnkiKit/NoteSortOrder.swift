//
//  NoteSortOrder.swift
//  AnkiKit
//

/// How the engine orders a note search. The engine sorts the whole result, so
/// a screen can show it page by page without rows changing places.
public enum NoteSortOrder: String, Sendable, Hashable, CaseIterable {
    case created
    case modified
    case sortField
    case due
    case interval
    case lapses
    case notetype

    /// Name of the engine's browser column.
    package var column: String {
        switch self {
        case .modified: "noteMod"
        case .created: "noteCrt"
        case .sortField: "noteFld"
        case .due: "cardDue"
        case .interval: "cardIvl"
        case .lapses: "cardLapses"
        case .notetype: "note"
        }
    }

    /// What was changed last or missed most comes first. All others run
    /// upwards.
    package var isReversed: Bool { self == .modified || self == .lapses }

    /// Cards that were never studied have neither a date nor a gap. The engine
    /// puts them first; here they belong at the end.
    public var putsNewLast: Bool { self == .due || self == .interval }
}
