//
//  NoteEditingDestinationView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 29.04.2026.
//

package import AnkiKit
package import SwiftUI

/// The editor that fits the note, for a sheet.
package struct NoteEditingDestinationView: View {
    private let note: NoteRecord
    private let onSave: () -> Void

    package init(note: NoteRecord, onSave: @escaping () -> Void) {
        self.note = note
        self.onSave = onSave
    }

    package var body: some View {
        NavigationStack {
            #if canImport(UIKit)
            if note.isImageOcclusionNote {
                EditImageOcclusionNoteView(noteId: note.id, onSave: onSave)
            } else {
                NoteEditorView(note: note, onSave: onSave)
            }
            #else
            NoteEditorView(note: note, onSave: onSave)
            #endif
        }
        .presentationSizing(.page)
    }
}
