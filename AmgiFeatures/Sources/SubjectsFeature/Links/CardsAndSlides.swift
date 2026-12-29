//
//  CardsAndSlides.swift
//  SubjectsFeature
//

import AnkiBackend
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Observation
import SwiftUI
import Theme
import UI

/// All cards of a folder and their slides: how many are linked, and the best
/// guess for the others.
@Observable @MainActor
final class CardsAndSlidesModel {
    struct Guess: Identifiable, Equatable, Sendable {
        let card: SlideCard
        /// Counted from zero.
        let page: Int
        /// This page fits at least twice as well as the next one.
        let isClear: Bool
        var id: NoteID { card.id }
    }

    struct Lecture: Identifiable, Equatable {
        let file: SubjectFile
        var guesses: [Guess]
        var id: SubjectFile.ID { file.id }
    }

    private(set) var lectures: [Lecture] = []
    private(set) var total = 0
    private(set) var linked = 0
    private(set) var withoutSlide = 0
    /// Cards that name no lecture, or one that is not in this folder.
    private(set) var lost = 0
    private(set) var isLoading = true
    var error: String?

    let subject: Subject
    let store: FolderStore
    private var files: SubjectFiles { store.files }

    init(subject: Subject, store: FolderStore) {
        self.subject = subject
        self.store = store
    }

    var clear: Int { lectures.reduce(0) { $0 + $1.guesses.count(where: \.isClear) } }

    /// The lectures come one after the other: reading a document takes a
    /// moment.
    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let files = files, subject = subject
            let cards = try await SlideCardReader().cards(of: store.settings(of: subject))
            let (documents, links) = try await backendOffload { (files.contents(of: subject).documents, files.links(of: subject).all) }
            let sorted = Sorted(cards, lectures: LectureFiles(documents), links: links)
            total = cards.count
            linked = sorted.linked
            withoutSlide = sorted.withoutSlide
            lost = sorted.lost
            lectures = []
            for file in documents {
                guard let open = sorted.open[file.id], let words = await PageReader.shared.words(of: file.url) else { continue }
                let guesses = try await backendOffload { open.compactMap { Self.guess($0, in: words) } }
                try Task.checkCancellation()
                lost += open.count - guesses.count
                if !guesses.isEmpty { lectures.append(Lecture(file: file, guesses: guesses)) }
            }
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
        }
    }

    struct Sorted: Equatable {
        var linked = 0
        var withoutSlide = 0
        var lost = 0
        var open: [SubjectFile.ID: [SlideCard]] = [:]

        init(_ cards: [SlideCard], lectures: LectureFiles, links: [NoteID: CardLinks.Choice]) {
            for card in cards {
                switch links[card.id] {
                case .slide: linked += 1
                case .noSlide: withoutSlide += 1
                case nil:
                    if card.mentions.contains(where: { lectures[$0.lecture] != nil }) {
                        linked += 1
                    } else if let file = card.lecture.flatMap({ lectures[$0] }) {
                        open[file.id, default: []].append(card)
                    } else {
                        lost += 1
                    }
                }
            }
        }
    }

    nonisolated static func guess(_ card: SlideCard, in words: PageWords) -> Guess? {
        let best = words.best(question: card.question, answer: card.answer, count: 2)
        guard let first = best.first else { return nil }
        return Guess(card: card, page: first.page, isClear: first.score >= 2 * (best.dropFirst().first?.score ?? 0))
    }

    // MARK: Changes

    /// - Parameter page: `nil` for a card that belongs to no slide.
    func link(_ guess: Guess, of lecture: Lecture, to page: Int?) {
        save([(guess, lecture, page)])
    }

    func linkClearOnes() {
        save(lectures.flatMap { lecture in lecture.guesses.filter(\.isClear).map { ($0, lecture, $0.page) } })
    }

    private func save(_ choices: [(guess: Guess, lecture: Lecture, page: Int?)]) {
        do {
            var links = files.links(of: subject)
            var identities: [SubjectFile.ID: UUID] = [:]
            for (guess, lecture, page) in choices {
                guard let page else {
                    links[guess.id] = .noSlide
                    continue
                }
                let file = lecture.file
                let identity = try identities[file.id] ?? files.madeIdentity(of: file, in: subject)
                identities[file.id] = identity
                links[guess.id] = .slide(PageItem.Source(
                    subject: subject.id, file: file.id, name: file.name, page: page, rect: .zero, document: identity
                ))
            }
            try files.save(links, of: subject)
            let done = Set(choices.map(\.guess.id)), none = choices.count { $0.page == nil }
            linked += choices.count - none
            withoutSlide += none
            for place in lectures.indices { lectures[place].guesses.removeAll { done.contains($0.id) } }
            lectures.removeAll { $0.guesses.isEmpty }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension SubjectFiles {
    /// The identity of a document that is not open.
    fileprivate func madeIdentity(of file: SubjectFile, in subject: Subject) throws -> UUID {
        let folder = writing(on: file, of: subject)
        var index = folder.loadIndex()
        if let id = index.id { return id }
        let id = UUID()
        index.id = id
        try folder.save(index)
        return id
    }
}

struct CardsAndSlidesView: View {
    private struct Choosing: Identifiable {
        let guess: CardsAndSlidesModel.Guess
        let lecture: CardsAndSlidesModel.Lecture
        let document: DocumentModel
        var id: NoteID { guess.id }
    }

    @State private var model: CardsAndSlidesModel
    @State private var choosing: Choosing?
    @State private var confirmsAll = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    init(subject: Subject, store: FolderStore) {
        _model = State(initialValue: CardsAndSlidesModel(subject: subject, store: store))
    }

    var body: some View {
        NavigationStack {
            List {
                summary
                ForEach(model.lectures) { lecture in
                    Section {
                        ForEach(lecture.guesses) { row($0, of: lecture) }
                    } header: {
                        HStack {
                            Text(lecture.file.name)
                            Spacer()
                            Text(lecture.guesses.count, format: .number)
                        }
                    }
                    .groupedRows()
                }
            }
            .groupedPage()
            .navigationTitle(L("Cards and Slides"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } }
            }
        }
        .presentationSizing(.page)
        .task { await model.load() }
        .sheet(item: $choosing) { choosing in
            SlideChooser(question: choosing.guess.card.shownQuestion, model: choosing.document) { page in
                model.link(choosing.guess, of: choosing.lecture, to: page)
            }
        }
        .subjectError($model.error)
    }

    // MARK: Parts

    private var summary: some View {
        Section {
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                Text("\(model.linked) of \(model.total) cards have their slide", bundle: .module)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                ProgressView(value: Double(model.linked), total: Double(max(model.total, 1)))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, AmgiSpacing.xs)
            if model.isLoading {
                HStack(spacing: AmgiSpacing.md) {
                    ProgressView()
                    Text("Reading the lectures…", bundle: .module).foregroundStyle(palette.textSecondary)
                }
            } else if model.clear > 0 {
                Button(L("Link the \(model.clear) Clear Ones…"), systemImage: "link") { confirmsAll = true }
                    .accessibilityIdentifier("slides.linkClear")
                    .confirmationDialog(
                        L("Link the \(model.clear) clear ones?"), isPresented: $confirmsAll, titleVisibility: .visible
                    ) {
                        Button(L("Link Them")) { model.linkClearOnes() }
                        Button(L("Cancel"), role: .cancel) {}
                    } message: {
                        Text("Their words fit one page much better than any other. You can change each of them later.", bundle: .module)
                    }
            }
        } footer: {
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Text("While you study, the slide can lie beside the card.", bundle: .module)
                if model.withoutSlide > 0 { Text("\(model.withoutSlide) cards belong to no slide.", bundle: .module) }
                if !model.isLoading, model.lost > 0 {
                    Text("For \(model.lost) cards no slide was found.", bundle: .module)
                }
            }
        }
        .groupedRows()
    }

    private func row(_ guess: CardsAndSlidesModel.Guess, of lecture: CardsAndSlidesModel.Lecture) -> some View {
        HStack(spacing: AmgiSpacing.lg) {
            Button { choose(guess, of: lecture) } label: {
                HStack(spacing: AmgiSpacing.lg) {
                    SlidePicture(file: lecture.file, page: guess.page)
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text(guess.card.shownQuestion)
                            .amgiFont(.body)
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(3)
                        Text("Page \(guess.page + 1)?", bundle: .module)
                            .amgiFont(.caption, .monospacedDigits)
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("Shows the slide and lets you choose another one"))
            Button(L("Link")) { model.link(guess, of: lecture, to: guess.page) }
                .buttonStyle(.bordered)
                .accessibilityLabel(L("Link \(guess.card.shownQuestion)"))
            MoreMenu(for: guess.card.shownQuestion) { others(guess, of: lecture) }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(L("No Slide"), systemImage: "minus.circle") { model.link(guess, of: lecture, to: nil) }
        }
        .contextMenu { others(guess, of: lecture) }
    }

    @ViewBuilder
    private func others(_ guess: CardsAndSlidesModel.Guess, of lecture: CardsAndSlidesModel.Lecture) -> some View {
        Button(L("Choose Another Page…"), systemImage: "doc.text.magnifyingglass") { choose(guess, of: lecture) }
        Button(L("Belongs to No Slide"), systemImage: "minus.circle") { model.link(guess, of: lecture, to: nil) }
    }

    private func choose(_ guess: CardsAndSlidesModel.Guess, of lecture: CardsAndSlidesModel.Lecture) {
        do {
            let document = try model.store.document(lecture.file, of: model.subject)
            document.keepsPlace = false
            document.setMode(.read)
            document.show(page: guess.page)
            choosing = Choosing(guess: guess, lecture: lecture, document: document)
        } catch {
            model.error = error.localizedDescription
        }
    }
}

/// A small picture of one page of a PDF.
struct SlidePicture: View {
    let file: SubjectFile
    let page: Int

    @State private var picture: UIImage?
    @Environment(\.palette) private var palette
    @Environment(\.displayScale) private var displayScale

    private static let width: CGFloat = 120

    var body: some View {
        Group {
            if let picture {
                Image(uiImage: picture).resizable().scaledToFit()
            } else {
                palette.surface.aspectRatio(4 / 3, contentMode: .fit)
            }
        }
        .frame(width: Self.width)
        .clipShape(.rect(cornerRadius: AmgiRadius.small))
        .overlay { RoundedRectangle(cornerRadius: AmgiRadius.small).strokeBorder(palette.border) }
        .accessibilityHidden(true)
        .task(id: page) { picture = await SlidePictures.shared.picture(of: file.url, page: page, pixels: Self.width * displayScale) }
    }
}

/// One renderer for all small pictures, so that a document is opened once.
@MainActor
private final class SlidePictures {
    static let shared = SlidePictures()
    private let renderer = PageRenderer()

    func picture(of document: URL, page: Int, pixels: CGFloat) async -> UIImage? {
        await renderer.page(page, of: document, pixels: pixels)
    }
}
