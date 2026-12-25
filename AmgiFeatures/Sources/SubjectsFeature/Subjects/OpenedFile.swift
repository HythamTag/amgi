//
//  OpenedFile.swift
//  SubjectsFeature
//

import AnkiKit
import SwiftUI

extension FolderStore {
    /// A document or a notebook, ready to cover the screen.
    func open(_ file: SubjectFile, of subject: Subject) throws -> DocumentModel {
        let file = try files.upgraded(file)
        let model = DocumentModel(
            file: file, folder: files.writing(on: file, of: subject), deckID: settings(of: subject).deckID.map { DeckID($0) }
        )
        recent.opened(file, in: subject)
        return model
    }
}

extension View {
    func covers(with file: Binding<DocumentModel?>, onClose: @escaping () -> Void) -> some View {
        fullScreenCover(item: file, onDismiss: onClose) { model in
            DocumentView(model: model) { file.wrappedValue = nil }
        }
    }
}
