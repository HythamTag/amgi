//
//  ExamMomentCard.swift
//  SubjectsFeature
//

import AnkiClients
import AnkiKit
import AppShared
import DecksFeature
import Dependencies
import SwiftUI
import Theme

/// On Home, for the day before an exam and the days after it.
struct ExamMomentCard: View {
    let moment: ExamMoment
    let store: FolderStore
    let onStudy: (DeckID) -> Void
    let onOpenFolder: (Subject) -> Void
    /// Opens a document above Home.
    let onOpen: (SubjectFile, Subject) -> Void

    @Environment(\.palette) private var palette
    @State private var weakest: [CardID] = []
    @State private var isStarting = false
    @State private var asks = false
    @State private var afterSheet: (() -> Void)?
    /// Not today; tomorrow it asks again.
    @AppStorage("home.examLater") private var later = ""
    @Dependency(\.collectionStore) private var collection
    @Dependency(\.deckClient) private var deckClient

    private var today: String { Date.now.formatted(.iso8601.year().month().day()) }

    var body: some View {
        switch moment {
        case .near(let subject, let exam, let isToday): near(subject, exam, isToday: isToday)
        case .over(let subject, let exam):
            if later != moment.id + today { over(subject, exam) }
        }
    }

    private func near(_ subject: Subject, _ exam: Date, isToday: Bool) -> some View {
        card(
            isToday ? L("Today: \(subject.name)") : L("Tomorrow: \(subject.name)"),
            weakest.isEmpty
                ? L("It starts at \(exam.formatted(date: .omitted, time: .shortened)).")
                : L("It starts at \(exam.formatted(date: .omitted, time: .shortened)). Nothing new now: only what you miss most.")
        ) {
            if !weakest.isEmpty {
                Button(L("Look at \(weakest.count) Cards"), systemImage: "play.fill") { study() }
                    .buttonStyle(.amgiProminent)
                    .disabled(isStarting)
                    .accessibilityIdentifier("exam.lastLook")
            }
            Button(L("Open the Folder"), systemImage: "folder") { onOpenFolder(subject) }
                .buttonStyle(.bordered)
        }
        .task(id: collection.generation) {
            guard let deck = await store.deck(of: subject) else { return }
            weakest = (try? await AfterExam().weakest(of: deck)) ?? []
        }
    }

    private func over(_ subject: Subject, _ exam: Date) -> some View {
        card(
            L("How was the exam in \(subject.name)?"),
            L("Write down what was asked while you still know it. Then choose what happens with the subject.")
        ) {
            Button(L("Answer…")) { asks = true }
                .buttonStyle(.amgiProminent)
                .accessibilityIdentifier("exam.answer")
            Button(L("Not Now")) { later = moment.id + today }
                .buttonStyle(.bordered)
        }
        .sheet(isPresented: $asks, onDismiss: runAfterSheet) {
            AfterExamSheet(subject: subject, exam: exam, store: store) { file in afterSheet = { onOpen(file, subject) } }
        }
    }

    private func runAfterSheet() {
        afterSheet?()
        afterSheet = nil
    }

    private func card(_ title: String, _ text: String, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(title)
                    .amgiFont(.cardTitle)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(text)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textSecondary)
            }
            HStack(spacing: AmgiSpacing.sm) { buttons() }
                .buttonBorderShape(.capsule)
        }
        .padding(AmgiSpacing.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.hero))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.exam")
    }

    private func study() {
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                let deck = try await deckClient.startRound(StudyRound(cards: weakest, order: .weakest))
                collection.apply(CollectionChanges(card: true, deck: true, studyQueues: true))
                onStudy(deck)
            } catch {
                store.error = error.localizedDescription
            }
        }
    }
}
