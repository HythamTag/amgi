//
//  SidePageKind.swift
//  SubjectsFeature
//

import Foundation
package import SwiftUI
import Theme
import UI

/// What a side page is for. Someone can have kinds of their own, each with a
/// name, a colour and a paper.
struct SidePageKind: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var colour: String
    var pattern: PaperPattern
    /// Not offered any more. Pages that have it already keep it.
    var isOff: Bool?

    var tint: FolderTint { FolderTint(rawValue: colour) ?? .blue }

    /// `nil` for the plain white one.
    var paper: Paper? {
        guard pattern != .empty else { return nil }
        var paper = Paper()
        paper.choose(pattern)
        return paper
    }

    // MARK: All of them

    static let key = "sidepages.kinds"
    private static let lastKey = "sidepages.last"
    static let derivation = "derivation"

    static var usual: [SidePageKind] {
        [
            SidePageKind(id: "note", name: L("Note"), colour: FolderTint.blue.rawValue, pattern: .empty),
            SidePageKind(id: derivation, name: L("Derivation"), colour: FolderTint.purple.rawValue, pattern: .empty),
            SidePageKind(id: "example", name: L("Example"), colour: FolderTint.green.rawValue, pattern: .empty),
            SidePageKind(id: "algorithm", name: L("Algorithm"), colour: FolderTint.orange.rawValue, pattern: .lines),
        ]
    }

    static func all(in defaults: UserDefaults = .standard) -> [SidePageKind] {
        guard let data = defaults.data(forKey: key), let own = try? JSONDecoder().decode([SidePageKind].self, from: data), !own.isEmpty else { return usual }
        return own
    }

    static func save(_ all: [SidePageKind], in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(all) else { return }
        defaults.set(data, forKey: key)
    }

    /// Those that a page can get. There is always one.
    static func offered(in defaults: UserDefaults = .standard) -> [SidePageKind] {
        let all = all(in: defaults), offered = all.filter { $0.isOff != true }
        return offered.isEmpty ? Array(all.prefix(1)) : offered
    }

    /// - Parameter id: `nil` for a page from the time when all of them were
    ///   derivations.
    static func of(_ id: String?, in defaults: UserDefaults = .standard) -> SidePageKind {
        let id = id ?? derivation
        return all(in: defaults).first { $0.id == id } ?? usual.first { $0.id == id }
            ?? SidePageKind(id: id, name: L("Side Page"), colour: FolderTint.gray.rawValue, pattern: .empty)
    }

    /// Of the next new page: the one that was used last. Nobody is asked, and
    /// the page itself can change it.
    static func next(in defaults: UserDefaults = .standard) -> SidePageKind {
        let offered = offered(in: defaults), last = defaults.string(forKey: lastKey)
        return offered.first { $0.id == last } ?? offered[0]
    }

    static func used(_ id: String, in defaults: UserDefaults = .standard) { defaults.set(id, forKey: lastKey) }
}

// MARK: Settings

/// The kinds of side pages: names, colours, paper, and own ones.
package struct SidePageSettingsView: View {
    @State private var kinds = SidePageKind.all()
    @State private var opened: String?
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    package init() {}

    package var body: some View {
        List {
            Section {
                ForEach(kinds.filter { $0.isOff != true }) { kind in
                    Button { opened = kind.id } label: {
                        HStack(spacing: AmgiSpacing.md) {
                            Circle().fill(kind.tint.color(in: scheme)).frame(width: 14, height: 14).accessibilityHidden(true)
                            Text(kind.name).foregroundStyle(palette.textPrimary)
                            Spacer(minLength: 0)
                            Text(kind.pattern.label).foregroundStyle(palette.textSecondary)
                            Image(systemName: "chevron.forward").foregroundStyle(palette.textSecondary).accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sidepage.kind")
                }
                .onMove { from, to in
                    var shown = kinds.filter { $0.isOff != true }
                    shown.move(fromOffsets: from, toOffset: to)
                    kinds = shown + kinds.filter { $0.isOff == true }
                }
                Button(L("New Kind…"), systemImage: "plus") {
                    let new = SidePageKind(id: UUID().uuidString, name: L("My Kind"), colour: FolderTint.teal.rawValue, pattern: .empty)
                    kinds.append(new)
                    opened = new.id
                }
                .accessibilityIdentifier("sidepage.new")
            } footer: {
                Text("A side page is empty paper that hangs on a slide or in a box. Its kind only gives it a name, a colour and a paper.", bundle: .module)
            }
            .groupedRows()
        }
        .groupedPage()
        .navigationTitle(L("Side Pages"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $opened) { id in
            if let place = kinds.firstIndex(where: { $0.id == id }) {
                SidePageKindView(kind: $kinds[place], canRemove: kinds.count { $0.isOff != true } > 1) {
                    kinds[place].isOff = true
                    opened = nil
                }
            }
        }
        .onChange(of: kinds) { _, new in SidePageKind.save(new) }
    }
}

private struct SidePageKindView: View {
    @Binding var kind: SidePageKind
    let canRemove: Bool
    let onRemove: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.palette) private var palette

    var body: some View {
        List {
            Section { TextField(L("Name"), text: $kind.name).accessibilityIdentifier("sidepage.name") }
                .groupedRows()
            Section {
                HStack(spacing: AmgiSpacing.xs) {
                    ForEach(FolderTint.allCases) { tint in
                        Button { kind.colour = tint.rawValue } label: {
                            Circle()
                                .fill(tint.color(in: scheme))
                                .frame(width: 28, height: 28)
                                .padding(4)
                                .overlay { if tint == kind.tint { Circle().strokeBorder(palette.textPrimary, lineWidth: 2) } }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tint.label)
                        .accessibilityAddTraits(tint == kind.tint ? .isSelected : [])
                    }
                }
            } header: {
                Text("Colour", bundle: .module)
            }
            .groupedRows()
            Section {
                Picker(L("Paper"), selection: $kind.pattern) {
                    ForEach(PaperPattern.allCases) { Text($0.label).tag($0) }
                }
            }
            .groupedRows()
            if canRemove {
                Section {
                    Button(L("Take Out of the List"), systemImage: "minus.circle", role: .destructive, action: onRemove)
                } footer: {
                    Text("Pages that have this kind already keep it.", bundle: .module)
                }
                .groupedRows()
            }
        }
        .groupedPage()
        .navigationTitle(kind.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
