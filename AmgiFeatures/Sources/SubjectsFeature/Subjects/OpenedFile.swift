//
//  OpenedFile.swift
//  SubjectsFeature
//

import AnkiKit
import SwiftUI

extension FolderStore {
    /// A document or a notebook, ready to cover the screen.
    func open(_ file: SubjectFile, of subject: Subject) throws -> DocumentModel {
        let model = try document(file, of: subject)
        recent.opened(model.file, in: subject)
        return model
    }

    /// The same without a note in the list of the last files.
    func document(_ file: SubjectFile, of subject: Subject) throws -> DocumentModel {
        let file = try files.upgraded(file), settings = settings(of: subject)
        let model = DocumentModel(
            file: file, folder: files.writing(on: file, of: subject), deckID: settings.deckID.map { DeckID($0) }, subject: subject.id
        )
        model.cards = DocumentCards(files: files, subject: subject, settings: settings)
        model.maps = SubjectMaps(files: files, subject: subject)
        model.subjectFolder = subject.url
        model.openSource = { [weak self] in
            guard let self else { throw SubjectFileError.gone($0.name) }
            return try open($0, besides: $1)
        }
        return model
    }

    /// The document that a piece is from, at that place. One that is open
    /// already is never opened twice: each would save over the other.
    private func open(_ source: PageItem.Source, besides openNow: [DocumentModel]) throws -> DocumentModel {
        // What is open may not have its identity on disk yet.
        openNow.forEach { $0.save() }
        guard let (subject, file) = files.find(source, in: places) else { throw SubjectFileError.gone(source.name) }
        let model = try openNow.first { $0.subject == subject.id && $0.file.id == file.id } ?? open(file, of: subject)
        model.show(source)
        return model
    }
}

extension View {
    /// - Parameter onStudy: starts a round with the cards of a page, or `nil`
    ///   where that can't be, such as in the middle of another round.
    func covers(
        with file: Binding<DocumentModel?>, onClose: @escaping () -> Void, onStudy: ((DeckID) -> Void)? = nil
    ) -> some View {
        modifier(DocumentCover(file: file, onClose: onClose, onStudy: onStudy))
    }
}

private struct DocumentCover: ViewModifier {
    @Binding var file: DocumentModel?
    let onClose: () -> Void
    let onStudy: ((DeckID) -> Void)?

    /// Only one thing can cover the screen, so the cards wait until the
    /// document is gone.
    @State private var round: DeckID?

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $file, onDismiss: closed) { model in
            OpenedFile(first: model, onClose: { file = nil }, onStudy: onStudy.map { _ in { deck in
                round = deck
                file = nil
            } })
        }
    }

    private func closed() {
        onClose()
        guard let round else { return }
        self.round = nil
        onStudy?(round)
    }
}

/// One document at a time. From a piece it goes to the slide and back.
private struct OpenedFile: View {
    let first: DocumentModel
    let onClose: () -> Void
    let onStudy: ((DeckID) -> Void)?

    @State private var next: DocumentModel?

    var body: some View {
        let model = next ?? first
        DocumentView(model: model, onStudy: onStudy) {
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
