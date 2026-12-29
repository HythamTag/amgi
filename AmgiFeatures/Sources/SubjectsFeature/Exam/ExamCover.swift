//
//  ExamCover.swift
//  SubjectsFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import SwiftUI

extension View {
    /// An exam over the whole screen, until it is closed.
    /// - Parameter onStudy: starts a round with the missed cards.
    func examCover(_ run: Binding<ExamRun?>, files: SubjectFiles, onClose: @escaping () -> Void, onStudy: @escaping (DeckID) -> Void) -> some View {
        modifier(ExamCover(run: run, files: files, onClose: onClose, onStudy: onStudy))
    }
}

private struct ExamCover: ViewModifier {
    @Binding var run: ExamRun?
    let files: SubjectFiles
    let onClose: () -> Void
    let onStudy: (DeckID) -> Void

    /// Only one thing can cover the screen, so the cards wait until the exam
    /// is gone.
    @State private var round: DeckID?

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $run, onDismiss: closed) { run in
            if let sheet = run.sheet {
                SheetExamView(run: run, files: files, sheet: sheet) { self.run = nil }
            } else {
                CardExamView(run: run, onStudy: study) { self.run = nil }
            }
        }
    }

    private func closed() {
        onClose()
        guard let round else { return }
        self.round = nil
        onStudy(round)
    }

    private func study(_ notes: [Int64]) {
        let current = run
        Task {
            do {
                round = try await ExamRound().start(notes)
                run = nil
            } catch {
                current?.error = error.localizedDescription
            }
        }
    }
}

/// A round of study with the questions that were missed.
struct ExamRound {
    @Dependency(\.cardClient) private var cardClient
    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.collectionStore) private var store

    @MainActor
    func start(_ notes: [Int64]) async throws -> DeckID {
        let deck = try await deckClient.startRound(StudyRound(cards: cardClient.cardIDsOfNotes(notes.map { NoteID($0) })))
        store.apply(CollectionChanges(card: true, deck: true, studyQueues: true))
        return deck
    }
}
