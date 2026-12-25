//
//  OpenedFile.swift
//  SubjectsFeature
//

import AnkiKit
import SwiftUI

/// The document or note that covers the screen.
enum OpenedFile: Identifiable {
    case document(DocumentModel)
    case note(NoteModel)

    var id: ObjectIdentifier {
        switch self {
        case .document(let model): ObjectIdentifier(model)
        case .note(let model): ObjectIdentifier(model)
        }
    }
}

extension FolderStore {
    func open(_ file: SubjectFile, of subject: Subject) throws -> OpenedFile {
        let opened: OpenedFile
        if file.isNote {
            opened = .note(try NoteModel(file: file))
        } else {
            opened = .document(DocumentModel(
                file: file, folder: files.writing(on: file, of: subject),
                deckID: settings(of: subject).deckID.map { DeckID($0) }
            ))
        }
        recent.opened(file, in: subject)
        return opened
    }
}

extension View {
    func covers(with file: Binding<OpenedFile?>, onClose: @escaping () -> Void) -> some View {
        fullScreenCover(item: file, onDismiss: onClose) { item in
            switch item {
            case .document(let model): DocumentView(model: model) { file.wrappedValue = nil }
            case .note(let model): NoteView(model: model) { file.wrappedValue = nil }
            }
        }
    }
}
