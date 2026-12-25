//
//  TagsSection.swift
//  BrowseFeature
//

import AnkiClients
import Dependencies
import SwiftUI
import Theme
import UI

/// The tags of a note, one row each, and a field that finds the tags that are
/// already in use.
struct TagsSection: View {
    /// As the note keeps them: words with spaces between.
    @Binding var tags: String

    @Environment(\.palette) private var palette
    @Dependency(\.tagClient) private var tagClient
    @State private var known: [String] = []
    @State private var typed = ""

    private var list: [String] { tags.split(whereSeparator: \.isWhitespace).map(String.init) }

    var body: some View {
        Section(L("Tags")) {
            ForEach(list, id: \.self) { tag in
                HStack {
                    Text(Self.title(of: tag))
                    Spacer()
                    Button(L("Remove \(Self.title(of: tag))"), systemImage: "xmark.circle.fill") {
                        tags = list.filter { $0 != tag }.joined(separator: " ")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(palette.textTertiary)
                }
            }
            TextField(L("Add a tag"), text: $typed)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.done)
                .onSubmit { add(typed) }
            ForEach(Self.matches(for: typed, in: known, without: list), id: \.self) { tag in
                Button(Self.title(of: tag), systemImage: "plus") { add(tag) }
            }
        }
        .task { known = (try? await tagClient.getAllTags()) ?? [] }
    }

    private func add(_ tag: String) {
        // A space would make two tags of it.
        let name = tag.split(whereSeparator: \.isWhitespace).joined(separator: "_")
        typed = ""
        guard !name.isEmpty, !list.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        tags = (list + [name]).joined(separator: " ")
    }

    nonisolated static func title(of tag: String) -> String {
        tag.replacingOccurrences(of: "::", with: " › ").replacingOccurrences(of: "_", with: " ")
    }

    nonisolated static func matches(for typed: String, in known: [String], without used: [String]) -> [String] {
        let words = typed.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let used = Set(used)
        return Array(known.lazy.filter { tag in
            !used.contains(tag) && words.allSatisfy { title(of: tag).localizedCaseInsensitiveContains($0) }
        }.prefix(5))
    }
}
