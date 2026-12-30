//
//  OpenedFile.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import Dependencies
import Handwriting
import SwiftUI
import Theme

extension FolderStore {
    /// A document or a notebook, ready to cover the screen.
    func open(_ file: SubjectFile, of subject: Subject) throws -> DocumentModel {
        let model = try document(file, of: subject)
        recent.opened(model.file, in: subject)
        return model
    }

    /// The same without a note in the list of the last files.
    /// - Parameter tools: those of the file that it lies beside.
    func document(_ file: SubjectFile, of subject: Subject, tools: WritingTools? = nil) throws -> DocumentModel {
        let file = try files.upgraded(file), settings = settings(of: subject)
        let model = DocumentModel(
            file: file, folder: files.writing(on: file, of: subject), tools: tools ?? WritingTools(),
            deckID: settings.deckID.map { DeckID($0) }, subject: subject.id
        )
        model.cards = DocumentCards(files: files, subject: subject, settings: settings)
        model.maps = SubjectMaps(files: files, subject: subject)
        model.subjectFolder = subject.url
        model.openSource = { [weak self] in
            guard let self else { throw SubjectFileError.gone($0.name) }
            return try open($0, besides: $1, tools: $2)
        }
        model.seconds = SecondFileSource { [files] in files.contents(of: subject) } open: { [weak self] in
            guard let self else { throw SubjectFileError.gone($0.name) }
            return try document($0, of: subject, tools: $1)
        }
        model.onClosed = { [weak self, weak model] in
            if let self, let model { nameByItself(model, in: subject) }
        }
        return model
    }

    /// The document that a piece is from, at that place. One that is open
    /// already is never opened twice: each would save over the other.
    private func open(_ source: PageItem.Source, besides openNow: [DocumentModel], tools: WritingTools?) throws -> DocumentModel {
        // What is open may not have its identity on disk yet.
        openNow.forEach { $0.save() }
        guard let (subject, file) = files.find(source, in: places) else { throw SubjectFileError.gone(source.name) }
        let model = try openNow.first { $0.subject == subject.id && $0.file.id == file.id } ?? (tools == nil ? open(file, of: subject) : document(file, of: subject, tools: tools))
        model.show(source)
        return model
    }
}

extension DocumentModel {
    /// The same place, as it is on the disk now: beside a card a slide can get
    /// new writing, and this one would save over it.
    func reopened() throws -> DocumentModel? {
        let new = try openSource?(
            PageItem.Source(
                subject: subject, file: file.id, name: file.name, page: currentPage,
                sheet: index.sheet(of: currentPage)?.id, rect: .zero, document: nil
            ),
            [], nil
        )
        new?.leftSecond = leftSecond
        return new
    }
}

extension View {
    /// After a round with its cards the document is open again.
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
    @State private var shown: DocumentModel?
    /// Where someone was when the round began.
    @State private var left: (round: DeckID, document: DocumentModel)?
    @Dependency(\.studyRounds) private var rounds

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $file, onDismiss: closed) { model in
            OpenedFile(first: model, onClose: { file = nil }, onStudy: onStudy.map { _ in { deck, document in
                round = deck
                left = (deck, document)
                file = nil
            } })
            .onAppear { shown = model }
        }
        .onChange(of: file == nil) { if file == nil { ThemeManager.shared.pageScheme = nil } }
        .onChange(of: rounds.count) {
            guard let left, left.round == rounds.ended else { return }
            self.left = nil
            // It can be gone or renamed by now: then nothing opens.
            if file == nil { file = try? left.document.reopened() }
        }
    }

    private func closed() {
        shown?.onClosed?()
        shown = nil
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
    let onStudy: ((DeckID, DocumentModel) -> Void)?

    @State private var next: DocumentModel?

    var body: some View {
        let model = next ?? first
        DocumentView(model: model, onStudy: onStudy.map { study in { study($0, model) } }) {
            guard let origin = model.origin else { return onClose() }
            origin.show(page: origin.currentPage)
            next = origin
        } onOpen: { new in
            // A slide of a document that waits below goes back to it.
            if !model.openDocuments.contains(where: { $0 === new }) { new.origin = model }
            next = new
        }
        .id(ObjectIdentifier(model))
        .sharedFiles { open($1, of: $0, over: model) }
        // However it closed, the app is as light as someone wanted it.
        .onDisappear { ThemeManager.shared.pageScheme = nil }
    }

    /// What another app gave lies on top. Closing it leads back.
    private func open(_ added: Added, of subject: Subject, over model: DocumentModel) {
        guard let file = added.only,
              let new = try? model.openSource?(
                  PageItem.Source(subject: subject.id, file: file.id, name: file.name, page: 0, sheet: nil, rect: .zero, document: nil),
                  model.openDocuments, nil
              ),
              !model.openDocuments.contains(where: { $0 === new })
        else { return }
        new.origin = model
        next = new
    }
}
