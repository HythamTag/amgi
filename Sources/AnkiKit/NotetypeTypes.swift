//
//  NotetypeTypes.swift
//  AnkiKit
//
//  Created by Vladimir Gusev on 01.04.2026.
//

/// Per-field config info for a notetype field — used by typed-answer rendering.
public struct NotetypeFieldInfo: Sendable {
    public let name: String
    public let ordinal: Int
    public let fontName: String
    public let fontSize: Int

    package init(name: String, ordinal: Int, fontName: String, fontSize: Int) {
        self.name = name
        self.ordinal = ordinal
        self.fontName = fontName
        self.fontSize = fontSize
    }
}

public struct NewNoteTemplate: Sendable {
    public let notetypeId: NotetypeID
    public var fields: [String]
    public var tags: [String]
    public let guid: String

    package init(notetypeId: NotetypeID, fields: [String], guid: String = "") {
        self.notetypeId = notetypeId
        self.fields = fields
        self.tags = []
        self.guid = guid
    }
}
