//
//  BrowseDestination.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 18.08.2026.
//

import AnkiClients
import AnkiKit
import AppShared
import CasePaths
import SwiftUI
import SwiftUINavigation
import Theme

/// Single source of truth for everything the browse screen presents, so two
/// sheets can never ask to show at once.
@CasePathable
@dynamicMemberLookup
enum BrowseDestination {
    case addNote
    case addImageOcclusion
    case duplicates
    case allTags
    case tags(Set<NoteID>)
    case changeDeck(Set<NoteID>)
    case info(NoteID)
    /// An empty set means the whole collection.
    case findReplace(Set<NoteID>)
    case dueDate(Set<NoteID>)
    case forget(Set<NoteID>)
    case delete(Set<NoteID>)
}

/// The sheets, dialogs and alerts of the browse screen.
struct BrowsePresentations: ViewModifier {
    let model: BrowseModel
    @Binding var destination: BrowseDestination?
    @State private var dueDate = ""

    func body(content: Content) -> some View {
        dialogs(sheets(content))
            .alert(
                L("Some changes didn't apply"),
                isPresented: Binding(
                    get: { model.errorMessage != nil },
                    set: { if !$0 { model.errorMessage = nil } }
                ),
                presenting: model.errorMessage
            ) { _ in
                Button(L("OK"), role: .cancel) {}
            } message: { message in
                Text(message)
            }
    }

    private func sheets(_ content: some View) -> some View {
        content
            .sheet(isPresented: $destination.addNote) {
                AddNoteView(preselectedDeckId: model.activeDeck?.id) {}
            }
            .sheet(isPresented: $destination.addImageOcclusion) {
                AddImageOcclusionNoteView(onSave: {}, preselectedDeckId: model.activeDeck?.id)
            }
            .sheet(isPresented: $destination.duplicates) {
                NavigationStack {
                    DuplicatesView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(L("Done")) { destination = nil }
                            }
                        }
                }
            }
            .sheet(isPresented: Binding($destination.findReplace)) {
                FindReplaceSheet(noteIDs: Array(destination?.findReplace ?? [])) { model.collectionChanged() }
            }
            .sheet(isPresented: Binding($destination.tags)) {
                BatchTagSheet(noteIDs: destination?.tags ?? [])
            }
            .sheet(isPresented: $destination.allTags) {
                TagsView { tag in
                    model.clearFilters()
                    model.searchText = ""
                    model.activeTag = tag
                }
            }
            .sheet(isPresented: Binding($destination.changeDeck)) {
                let ids = destination?.changeDeck ?? []
                DeckPickerSheet(title: L("Change Deck")) { deck in run(.cards(.move(to: deck.id)), on: ids) }
            }
            .sheet(isPresented: Binding($destination.info)) {
                if let id = destination?.info { CardInfoSheet(.note(id)) }
            }
    }

    private func dialogs(_ content: some View) -> some View {
        content
            .alert(
                L("Delete \(destination?.delete?.count ?? 0) notes?"),
                isPresented: Binding($destination.delete),
                presenting: destination?.delete
            ) { ids in
                Button(L("Delete"), role: .destructive) { run(.delete, on: ids) }
                Button(L("Cancel"), role: .cancel) {}
            } message: { _ in
                Text("Their cards and review history are deleted too.", bundle: .module)
            }
            .alert(
                L("Forget these cards?"),
                isPresented: Binding($destination.forget),
                presenting: destination?.forget
            ) { ids in
                Button(L("Forget"), role: .destructive) { run(.cards(.forget()), on: ids) }
                Button(L("Cancel"), role: .cancel) {}
            } message: { _ in
                Text("They become new cards again and lose their schedule.", bundle: .module)
            }
            .alert(
                L("Set Due Date"),
                isPresented: Binding($destination.dueDate),
                presenting: destination?.dueDate
            ) { ids in
                TextField(L("Days"), text: $dueDate)
                    .keyboardType(.numbersAndPunctuation)
                Button(L("Set")) {
                    let days = dueDate.trimmingCharacters(in: .whitespaces)
                    if !days.isEmpty { run(.cards(.setDueDate(days)), on: ids) }
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: { _ in
                Text("0 = today, 1 = tomorrow, 3-7 = a random day in that range. Append ! to also reset the interval, e.g. 3!.", bundle: .module)
            }
    }

    private func run(_ action: NoteAction, on ids: Set<NoteID>) {
        Task { await model.perform(action, on: ids) }
    }
}
