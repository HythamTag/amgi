//
//  NoteActionButtons.swift
//  BrowseFeature
//

import AnkiClients
import AnkiKit
import AppCore
import SwiftUI
import Theme

/// Everything that can be done to one or more notes, as menu content. The
/// same list serves the row's context menu, the open note's menu and the
/// selection bar, so an action is always in the same place.
struct NoteActionButtons: View {
    let model: BrowseModel
    let ids: Set<NoteID>
    var includesDelete = true
    let present: (BrowseDestination) -> Void

    var body: some View {
        if !ids.isEmpty {
            NoteFlagPicker(model: model, ids: ids)
            Section {
                if let id = ids.first, ids.count == 1 {
                    Button(L("Card Info…"), systemImage: "info.circle") { present(.info(id)) }
                }
                Button(L("Change Deck…"), systemImage: "folder") { present(.changeDeck(ids)) }
            }
            Section {
                if ids.isSubset(of: model.suspended) {
                    Button(L("Unsuspend"), systemImage: "play.circle") { run(.cards(.unsuspend)) }
                } else {
                    Button(L("Suspend"), systemImage: "pause.circle") { run(.cards(.suspend)) }
                }
                Button(L("Bury Until Tomorrow"), systemImage: "moon.zzz") { run(.cards(.bury)) }
                Button(L("Set Due Date…"), systemImage: "calendar.badge.clock") { present(.dueDate(ids)) }
                Button(L("Forget…"), systemImage: "arrow.counterclockwise") { present(.forget(ids)) }
            }
            Section {
                Button(L("Mark"), systemImage: "star") { run(.mark) }
                Button(L("Remove Mark"), systemImage: "star.slash") { run(.unmark) }
                Button(L("Add Tags…"), systemImage: "tag") { present(.tags(ids)) }
                if ids.count > 1 {
                    Button(L("Find & Replace…"), systemImage: "text.magnifyingglass") {
                        present(.findReplace(ids))
                    }
                }
            }
            if includesDelete {
                Section {
                    Button(L("Delete…"), systemImage: "trash", role: .destructive) { present(.delete(ids)) }
                }
            }
        }
    }

    private func run(_ action: NoteAction) {
        Task { await model.perform(action, on: ids) }
    }
}

/// The flags as one row of colours, the way Mail and Reminders show them.
struct NoteFlagPicker: View {
    let model: BrowseModel
    let ids: Set<NoteID>

    var body: some View {
        Picker(L("Flag"), selection: Binding(
            get: { shared },
            set: { flag in Task { await model.perform(.cards(.flag(flag)), on: ids) } }
        )) {
            ForEach(CardFlag.all, id: \.self) { flag in
                Label(CardFlag.name(flag), systemImage: CardFlag.symbol(flag))
                    .tint(CardFlag.color(flag))
                    .tag(flag)
            }
        }
        .pickerStyle(.palette)
    }

    /// The flag all the notes have; "no flag" when they differ.
    private var shared: UInt32 {
        let values = Set(ids.map { model.flags[$0] ?? 0 })
        return values.count == 1 ? values.first ?? 0 : 0
    }
}

/// The bottom bar while selecting several notes.
struct NoteSelectionBar: View {
    let model: BrowseModel
    let ids: Set<NoteID>
    let present: (BrowseDestination) -> Void

    var body: some View {
        Group {
            Menu {
                NoteFlagPicker(model: model, ids: ids)
            } label: {
                Label(L("Flag"), systemImage: "flag")
            }
            Spacer()
            Button(L("Tags"), systemImage: "tag") { present(.tags(ids)) }
            Spacer()
            Menu {
                NoteActionButtons(model: model, ids: ids, includesDelete: false, present: present)
            } label: {
                Label(L("More"), systemImage: "ellipsis")
            }
            Spacer()
            Button(L("Delete"), systemImage: "trash", role: .destructive) { present(.delete(ids)) }
        }
        .disabled(ids.isEmpty)
    }
}
