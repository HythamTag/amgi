//
//  MapInsideSheet.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// Puts a map into a box: the branch below it, an empty one, or one that is in
/// the folder already.
struct MapInsideSheet: View {
    let map: MapModel
    let maps: SubjectMaps
    let own: SubjectFile
    let box: MapBox
    let onError: (any Error) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var others: [SubjectMaps.Closed]?

    private var name: String { box.title.isEmpty ? L("No Name") : box.title }
    private var below: Int { map.map.hidden(below: box.id) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if below > 0 {
                        choice(L("The \(below) Boxes Below It"), "arrow.down.right.and.arrow.up.left") { try map.split(box.id, maps: maps) }
                            .accessibilityIdentifier("map.inside.branch")
                    }
                    choice(L("A New Map"), "plus") { try map.addMap(in: box.id, maps: maps) }
                        .accessibilityIdentifier("map.inside.new")
                } footer: {
                    if below > 0 {
                        Text("They move to a map of their own, and this box shows a small picture of it.", bundle: .module)
                    }
                }
                .groupedRows()
                if let others, !others.isEmpty {
                    Section {
                        ForEach(others) { other in
                            choice(other.file.name, NotebookKind.map.symbol) {
                                map.setInside(try maps.lastingSource(of: other.file), in: box.id)
                            }
                        }
                    } header: {
                        Text("Maps in This Folder", bundle: .module)
                    }
                    .groupedRows()
                }
            }
            .groupedPage()
            .navigationTitle(L("A Map Inside “\(name)”"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .task { others = maps.all().filter { $0.file.id != own.id } }
    }

    private func choice(_ title: String, _ symbol: String, _ action: @escaping () throws -> Void) -> some View {
        Button {
            dismiss()
            do { try action() } catch { onError(error) }
        } label: {
            Label(title, systemImage: symbol)
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
