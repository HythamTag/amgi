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
            file: file, folder: files.writing(on: file, of: subject), deckID: settings(of: subject).deckID.map { DeckID($0) },
            subject: subject.id
        )
        model.openSource = { [weak self] in
            guard let self else { throw SubjectFileError.gone($0.name) }
            return try open($0, besides: $1)
        }
        recent.opened(file, in: subject)
        return model
    }

    /// The document that a piece is from, at that place. A document that moved
    /// to another folder is found by its name. One that is open already is
    /// never opened twice: each would save over the other.
    private func open(_ source: PageItem.Source, besides openNow: [DocumentModel]) throws -> DocumentModel {
        let ordered = subjects.filter { $0.id == source.subject } + subjects.filter { $0.id != source.subject }
        for subject in ordered {
            let contents = files.contents(of: subject), all = contents.documents + contents.notebooks
            let file = all.first { $0.id == source.file && subject.id == source.subject } ?? all.first { $0.name == source.name }
            guard let file else { continue }
            let model = try openNow.first { $0.subject == subject.id && $0.file.id == file.id } ?? open(file, of: subject)
            model.show(source)
            return model
        }
        throw SubjectFileError.gone(source.name)
    }
}

extension View {
    func covers(with file: Binding<DocumentModel?>, onClose: @escaping () -> Void) -> some View {
        fullScreenCover(item: file, onDismiss: onClose) { model in
            OpenedFile(first: model) { file.wrappedValue = nil }
        }
    }
}

/// One document at a time. From a piece it goes to the slide and back.
private struct OpenedFile: View {
    let first: DocumentModel
    let onClose: () -> Void

    @State private var next: DocumentModel?

    var body: some View {
        let model = next ?? first
        DocumentView(model: model) {
            guard let origin = model.origin else { return onClose() }
            origin.show(page: origin.currentPage)
            next = origin
        } onOpen: { new in
            // A slide of a document that waits below goes back to it.
            if !model.openDocuments.contains(where: { $0 === new }) { new.origin = model }
            next = new
        }
        .id(ObjectIdentifier(model))
    }
}
