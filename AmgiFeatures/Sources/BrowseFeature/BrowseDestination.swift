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
    case edit(NoteRecord)
    case info(NoteID)
    /// An empty set means the whole collection.
    case findReplace(Set<NoteID>)
    case dueDate(Set<NoteID>)
    /// The list as it is now, one card after the other.
    case check([NoteID])
    case forget(Set<NoteID>)
    case delete(Set<NoteID>)
}

/// The sheets, dialogs and alerts of the browse screen.
struct BrowsePresentations: ViewModifier {
    let model: BrowseModel
    @Binding var destination: BrowseDestination?

    func body(content: Content) -> some View {
        dialogs(sheets(content))
            .alert(
                L("Not everything was changed"),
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
            .sheet(item: $destination.edit) { note in
                NoteEditingDestinationView(note: note) {}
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
                DeckPickerSheet(title: L("Move to Deck")) { deck in run(.cards(.move(to: deck.id)), on: ids) }
            }
            .sheet(isPresented: Binding($destination.dueDate)) {
                let ids = destination?.dueDate ?? []
                ChangeDateSheet(count: ids.count) { run(.cards(.setDueDate($0)), on: ids) }
            }
            .fullScreenCover(isPresented: Binding($destination.check)) {
                CardCheckView(destination?.check ?? [], model: BrowseModel(), title: model.listTitle)
            }
            .sheet(isPresented: Binding($destination.info)) {
                if let id = destination?.info { CardInfoSheet(.note(id)) }
            }
    }

    private func dialogs(_ content: some View) -> some View {
        content
            .alert(
                L("Delete \(destination?.delete?.count ?? 0) cards?"),
                isPresented: Binding($destination.delete),
                presenting: destination?.delete
            ) { ids in
                Button(L("Delete"), role: .destructive) { run(.delete, on: ids) }
                Button(L("Cancel"), role: .cancel) {}
            } message: { _ in
                Text("Your answers to them are deleted too.", bundle: .module)
            }
            .alert(
                L("Start these cards from zero?"),
                isPresented: Binding($destination.forget),
                presenting: destination?.forget
            ) { ids in
                Button(L("Start From Zero"), role: .destructive) { run(.cards(.forget(keepOrder: true, forgetMisses: true)), on: ids) }
                Button(L("Cancel"), role: .cancel) {}
            } message: { _ in
                Text("They become new cards again. Your answers so far stay.", bundle: .module)
            }
    }

    private func run(_ action: NoteAction, on ids: Set<NoteID>) {
        Task { await model.perform(action, on: ids) }
    }
}
