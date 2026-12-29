//
//  CardSlidePanel.swift
//  SubjectsFeature
//

import AnkiBackend
package import AnkiKit
package import AppShared
import Observation
package import SwiftUI
import Theme
import UI

/// Gives the study screen the slide of a card.
package struct SubjectCardSlides: CardSlideProviding {
    package init() {}

    package func hasSlides() async -> Bool {
        let files = SubjectFiles()
        return (try? await backendOffload { try files.subjects().contains { !files.contents(of: $0).documents.isEmpty } }) ?? false
    }

    package func panel(
        note: NoteID, isRevealed: Bool, isCovering: Binding<Bool>, isMissing: Binding<Bool>?, onClose: @escaping () -> Void
    ) -> AnyView {
        AnyView(CardSlidePanel(note: note, isRevealed: isRevealed, isCovering: isCovering, isMissing: isMissing, onClose: onClose))
    }
}

/// Finds the slide of each card, and keeps the document open while the cards
/// stay in it.
@Observable @MainActor
final class CardSlideModel {
    /// `nil` while it is looked for.
    private(set) var slide: CardSlide?
    private(set) var document: DocumentModel?
    /// Which one of the guesses is on screen.
    private(set) var guess = 0
    var error: String?

    let store: FolderStore
    @ObservationIgnored private var note: NoteID?

    init(store: FolderStore = FolderStore()) { self.store = store }

    func load(_ note: NoteID) async {
        if store.subjects.isEmpty { store.load() }
        self.note = note
        slide = nil
        do {
            let found = try await store.slide(of: note)
            guard !Task.isCancelled, self.note == note else { return }
            guess = 0
            switch found {
            case .page(let place): try show(place)
            case .guesses(let places): try places.first.map(show)
            case .noSlide, .unknown, .noFolder: break
            }
            slide = found
        } catch is CancellationError {
            return
        } catch {
            guard self.note == note else { return }
            slide = .noFolder
            self.error = error.localizedDescription
        }
    }

    private func show(_ place: SlidePlace) throws {
        if document?.file != place.file || document?.subject != place.subject.id {
            document?.save()
            let new = try store.document(place.file, of: place.subject)
            new.keepsPlace = false
            new.setMode(.read)
            new.map?.isFixed = true
            document = new
        }
        if let box = place.box, let map = document?.map, map.map[box] != nil {
            map.choose(box)
        } else if let document { document.show(page: min(max(place.page, 0), max(document.pageCount - 1, 0))) }
    }

    func showNextGuess() {
        guard case .guesses(let places) = slide, !places.isEmpty else { return }
        guess = (guess + 1) % places.count
        do { try show(places[guess]) } catch { self.error = error.localizedDescription }
    }

    /// Another document of the folder, to look for the page there.
    func show(_ file: SubjectFile, of subject: Subject) {
        let place = SlidePlace(subject: subject, file: file, page: 0)
        do {
            try show(place)
            guess = 0
            slide = .guesses([place])
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Links

    /// The page that is on screen now.
    func linkShownPage() {
        guard let document, let subject = subject else { return }
        change(.slide(document.source(page: document.currentPage, box: document.map?.one?.id)), in: subject)
        slide = .page(SlidePlace(subject: subject, file: document.file, page: document.currentPage))
    }

    func linkToNone() {
        guard let subject else { return }
        change(.noSlide, in: subject)
        slide = .noSlide
    }

    /// Looks again as if nobody had chosen.
    func forgetChoice() async {
        guard let note else { return }
        for subject in store.subjects { change(nil, in: subject) }
        await load(note)
    }

    private func change(_ choice: CardLinks.Choice?, in subject: Subject) {
        guard let note else { return }
        do {
            // The identity of the document has to be on disk with it.
            document?.save()
            try store.files.changeLink(of: note, in: subject, to: choice)
        } catch {
            self.error = error.localizedDescription
        }
    }

    var subject: Subject? {
        switch slide {
        case .page(let place): place.subject
        case .guesses(let places): places.first?.subject
        case .unknown(let subject): subject
        case .noSlide, .noFolder, nil: nil
        }
    }
}

/// The slide beside a card.
private struct CardSlidePanel: View {
    let note: NoteID
    let isRevealed: Bool
    @Binding var isCovering: Bool
    let isMissing: Binding<Bool>?
    let onClose: () -> Void

    @State private var model = CardSlideModel()
    @State private var opened: DocumentModel?
    /// The card whose slide was asked for before its answer.
    @State private var early: NoteID?
    @Environment(\.palette) private var palette

    private var isShown: Bool { isRevealed || early == note }

    var body: some View {
        VStack(spacing: 0) {
            if isMissing?.wrappedValue == true {
                // With nothing in it, it might not look for the next slide.
                Color.clear.frame(height: 0)
            } else {
                bar
                Divider()
                ZStack {
                    pages
                    if isShown { state } else { waiting }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if isShown, case .guesses(let places) = model.slide { question(places.count) }
                }
            }
        }
        .background(palette.background)
        .task(id: note) { await model.load(note) }
        .onDisappear { model.document?.save() }
        .onChange(of: opened == nil) { _, isClosed in isCovering = !isClosed }
        .onChange(of: hasSlide) { _, new in
            // While the next one is looked for, the room stays as it is.
            if let new { isMissing?.wrappedValue = !new }
        }
        .covers(with: $opened, onClose: returnFromDocument)
        .subjectError($model.error)
    }

    // MARK: Bar

    private var hasSlide: Bool? {
        switch model.slide {
        case nil: nil
        case .page, .guesses: true
        case .noSlide, .unknown, .noFolder: false
        }
    }

    private var bar: some View {
        HStack(spacing: AmgiSpacing.md) {
            VStack(alignment: .leading, spacing: 0) {
                Text(document?.file.name ?? L("Slide"))
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                if let document, !document.isBoard {
                    Text("Page \(document.index.name(of: document.currentPage))", bundle: .module)
                        .amgiFont(.caption, .monospacedDigits)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let document {
                Button(L("Open")) { open(document) }
                    .accessibilityLabel(L("Open the whole document"))
                    .accessibilityIdentifier("slide.open")
            }
            if isShown, model.subject != nil { menu }
            PanelCloseButton(L("Close"), action: onClose)
        }
        .frame(minHeight: 44)
        .padding(.leading, AmgiSpacing.lg)
        .padding(.trailing, AmgiSpacing.sm)
        .background(palette.surface)
    }

    /// What is on screen, unless it would give the answer away.
    private var document: DocumentModel? {
        guard isShown else { return nil }
        switch model.slide {
        case .page, .guesses: return model.document
        default: return nil
        }
    }

    private var menu: some View {
        Menu {
            if let document {
                Button(L("Link to Page \(document.index.name(of: document.currentPage))"), systemImage: "link") { model.linkShownPage() }
            }
            documentsMenu
            Button(L("Belongs to No Slide"), systemImage: "minus.circle") { model.linkToNone() }
        } label: {
            Label(L("More"), systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityIdentifier("slide.menu")
    }

    @ViewBuilder
    private var documentsMenu: some View {
        if let subject = model.subject {
            Menu(L("Another Document"), systemImage: "doc.on.doc") {
                ForEach(model.store.files.contents(of: subject).documents) { file in
                    Button(file.name) { model.show(file, of: subject) }
                }
            }
        }
    }

    // MARK: Content

    /// The slide lies there with its face down, in the colour of its folder.
    private var waiting: some View {
        let shape = RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous)
        let tint = model.subject.map { model.store.settings(of: $0).tint } ?? .blue
        return VStack(spacing: AmgiSpacing.lg) {
            ZStack {
                tint.banner
                CoverArt(kind: .init(model.subject?.name ?? ""))
            }
            .aspectRatio(1.6, contentMode: .fit)
            .clipShape(shape)
            .amgiChromeShadow(shape, radius: 12, y: 8, opacity: 0.2)
            .background {
                shape.fill(BookLook.sheetBelow).rotationEffect(.degrees(2.5)).offset(x: AmgiSpacing.xs, y: AmgiSpacing.xs)
            }
            .frame(maxWidth: 360)
            // Its colour is known as soon as the slide is found.
            .opacity(model.subject == nil ? 0 : 1)
            .accessibilityHidden(true)
            VStack(spacing: AmgiSpacing.xs) {
                Text("The slide comes with the answer.", bundle: .module)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textSecondary)
                Button(L("Show It Now")) { early = note }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("slide.early")
            }
        }
        .padding(AmgiSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var state: some View {
        switch model.slide {
        case nil:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .page, .guesses:
            EmptyView()
        case .noSlide:
            nothing(L("This Card Belongs to No Slide")) {
                Button(L("Look Again")) { Task { await model.forgetChoice() } }
            }
        case .unknown:
            nothing(L("No Slide Found")) { documentsMenu }
        case .noFolder:
            nothing(L("No Slide Found"), detail: L("Slides come from the folder that this deck belongs to.")) {}
        }
    }

    /// They are ready behind the question, so that they come with the answer
    /// at once. Two views of one document would fight about it.
    @ViewBuilder
    private var pages: some View {
        if let shown = model.document, opened == nil {
            SlidePages(model: shown)
                .opacity(document == nil ? 0 : 1)
                .allowsHitTesting(document != nil)
                .accessibilityHidden(document == nil)
        } else {
            Color.clear
        }
    }

    private func nothing(_ title: String, detail: String? = nil, @ViewBuilder actions: () -> some View) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "doc.questionmark")
        } description: {
            if let detail { Text(detail) }
        } actions: {
            actions()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Its words fit, but only a person knows. The page can be another one
    /// than the first guess: scroll there and link that.
    private func question(_ count: Int) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            Text("Is this the right page?", bundle: .module)
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
            Spacer(minLength: 0)
            if count > 1 {
                Button(L("Try Another")) { model.showNextGuess() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("slide.another")
            }
            Button(L("Link to Page \(model.document.map { $0.index.name(of: $0.currentPage) } ?? "1")")) { model.linkShownPage() }
                .buttonStyle(.amgiProminent)
                .accessibilityIdentifier("slide.link")
        }
        .padding(AmgiSpacing.md)
        .background(palette.surface)
    }

    // MARK: The whole document

    private func open(_ document: DocumentModel) {
        document.keepsPlace = true
        document.closeTitle = L("Back to Card")
        document.setMode(.write)
        document.map?.isFixed = false
        if document.map == nil { document.show(page: document.currentPage) }
        opened = document
    }

    private func returnFromDocument() {
        guard let document = model.document else { return }
        document.keepsPlace = false
        document.setMode(.read)
        document.map?.isFixed = true
        if document.map == nil { document.show(page: document.currentPage) }
    }
}
