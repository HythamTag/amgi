//
//  SheetExamView.swift
//  SubjectsFeature
//

import Handwriting
import SwiftUI
import Theme
import UI

/// An exam or a worksheet of the folder: first with the clock, then beside
/// its solution. Some have a sheet of their own for the answers.
struct SheetExamView: View {
    let run: ExamRun
    let files: SubjectFiles
    let sheet: SubjectFile
    let onClose: () -> Void

    @State private var model: DocumentModel?

    var body: some View {
        NavigationStack {
            if let model {
                if run.isHandedIn {
                    SheetExamCheck(run: run, model: model, files: files, onClose: close)
                } else {
                    SheetExamWriting(run: run, model: model, onClose: close)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if model == nil { model = opened() }
        }
        .onDisappear { model?.saveSheets() }
    }

    /// What is written lies in the folder of this try.
    private func opened() -> DocumentModel {
        let new = DocumentModel(file: sheet, folder: run.place.folder, subject: run.subject.id)
        if let paper = answerSheet {
            new.show(second: DocumentModel(file: paper, folder: run.place.answers, tools: new.tools, subject: run.subject.id))
        }
        return new
    }

    private var answerSheet: SubjectFile? {
        guard let id = run.exam.answers else { return nil }
        let documents = files.contents(of: run.subject).documents
        // It can lie somewhere else by now.
        return documents.first { $0.id == id } ?? ExamSheets(documents).paper(for: sheet)
    }

    private func close() {
        model?.saveSheets()
        run.save()
        onClose()
    }
}

private extension DocumentModel {
    /// The one with the answers, when it is not the exam itself.
    var answers: DocumentModel? { second }

    func saveSheets() {
        save()
        answers?.save()
    }
}

/// While it is written. No cards, no maps and no solution here.
private struct SheetExamWriting: View {
    let run: ExamRun
    let model: DocumentModel
    let onClose: () -> Void

    /// Where the questions are on the answer sheet.
    @State private var places: [String: Int] = [:]
    @State private var isPaused = false
    @State private var asksToHandIn = false
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        sheets
            .ignoresSafeArea(edges: .bottom)
            .background(palette.background)
            .overlay(alignment: .bottom) {
                PenBar(tools: model.tools, onUndo: front.undo, onRedo: front.redo) {
                    Button(L("Space Below This Page"), systemImage: "rectangle.bottomhalf.inset.filled") { front.addSpace(below: front.currentPage) }
                    Button(L("New Page Behind This One"), systemImage: "plus") { front.addPage(after: front.currentPage) }
                }
                .padding(.bottom, AmgiSpacing.sm)
            }
            .overlay { if isPaused { ExamBreak { isPaused = false } } }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .examClock(run, tools: model.tools, isPaused: $isPaused, onHandIn: handIn)
            .onChange(of: scenePhase) { _, phase in if phase != .active { model.saveSheets() } }
            .task { await findPlaces() }
            .sheetErrors(of: model, run)
    }

    /// The one that someone touched last.
    private var front: DocumentModel { model.front }

    @ViewBuilder
    private var sheets: some View {
        if let answers = model.answers {
            BothSides(first: L("Questions"), second: L("Answer Sheet")) {
                SlidePages(model: model)
            } right: {
                SlidePages(model: answers)
            }
        } else {
            SlidePages(model: model)
        }
    }

    private func findPlaces() async {
        guard let answers = model.answers else { return }
        let outline = await ExamPages.outline(of: answers.file.url)
        if !Task.isCancelled { places = outline.pages(of: run.exam.questions.map(\.title)) }
    }

    private func show(_ question: ExamTry.Question) {
        model.show(page: question.page)
        if let page = places[question.title] { model.answers?.show(page: page) }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(L("Close"), systemImage: "xmark", action: onClose).labelStyle(.iconOnly)
                .accessibilityHint(L("The clock stands still until you come back"))
        }
        if sizeClass != .compact {
            ToolbarItem(placement: .topBarLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.file.shortName).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary).lineLimit(1)
                    Text(front.pageTitle)
                        .amgiFont(.micro, .monospacedDigits)
                        .foregroundStyle(palette.textSecondary)
                }
                // The bar would leave only a few letters of it.
                .fixedSize()
                .padding(.trailing, AmgiSpacing.md)
            }
        }
        ToolbarItem(placement: .principal) { ExamClockLabel(run: run) { isPaused = true } }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if !run.exam.questions.isEmpty { menu.disabled(isPaused) }
            Button(L("Hand In")) { asksToHandIn = true }
                .accessibilityIdentifier("exam.handIn")
                .confirmationDialog(L("Hand in now?"), isPresented: $asksToHandIn, titleVisibility: .visible) {
                    Button(L("Hand In"), action: handIn)
                    Button(L("Stop Without Handing In")) {
                        run.handIn(isStopped: true)
                        model.saveSheets()
                    }
                } message: {
                    Text("\(ExamText.left(run)) Then you see the solution beside your sheet.", bundle: .module)
                }
        }
    }

    private var menu: some View {
        Menu {
            ForEach(run.exam.questions) { question in
                Button { show(question) } label: {
                    Text(verbatim: "\(question.title), \(question.points.pointsText)")
                }
            }
        } label: {
            Label(L("Go to a Question"), systemImage: "list.number")
        }
        .accessibilityIdentifier("exam.questions")
    }

    private func handIn() {
        model.saveSheets()
        run.handIn()
    }
}

/// The own sheet beside the solution. It can still be written on, to correct
/// it with another colour.
private struct SheetExamCheck: View {
    let run: ExamRun
    let model: DocumentModel
    let files: SubjectFiles
    let onClose: () -> Void

    @State private var solution: DocumentModel?
    /// Where the questions are in the solution, and on the answer sheet.
    @State private var places: [String: Int] = [:]
    @State private var answerPlaces: [String: Int] = [:]
    /// Instead of the answer sheet.
    @State private var showsQuestions = false
    @State private var showsPoints = false
    @State private var choosesSolution = false
    @Environment(\.palette) private var palette

    var body: some View {
        sides
            .overlay(alignment: .bottom) {
                PenBar(tools: model.tools, onUndo: model.front.undo, onRedo: model.front.redo, more: {}).padding(.bottom, AmgiSpacing.sm)
            }
            .background(palette.background)
            .safeAreaInset(edge: .bottom, spacing: 0) { ExamPointsBar(run: run) { showsPoints = true } }
            .navigationTitle(model.file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(solution == nil ? L("Choose the Solution…") : L("Another Solution…"), systemImage: "doc.badge.gearshape") {
                        choosesSolution = true
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done"), action: onClose).accessibilityIdentifier("exam.done")
                }
            }
            .task { await findAnswers() }
            .task(id: run.exam.solution) { await loadSolution() }
            .onChange(of: run.open) { showQuestion() }
            .sheet(isPresented: $showsPoints) { ExamPointsSheet(run: run) }
            .sheet(isPresented: $choosesSolution) {
                SolutionPicker(documents: files.contents(of: run.subject).documents, chosen: run.exam.solution) { run.setSolution($0) }
            }
            .sheetErrors(of: model, run)
    }

    private var sides: some View {
        BothSides(first: L("My Sheet"), second: L("Solution"), title: solution.map { L("Solution: \($0.file.name)") }) {
            ownSide
        } right: {
            solutionSide
        }
    }

    @ViewBuilder
    private var ownSide: some View {
        if let answers = model.answers {
            VStack(spacing: 0) {
                Picker(L("Show"), selection: $showsQuestions) {
                    Text("Answer Sheet", bundle: .module).tag(false)
                    Text("Questions", bundle: .module).tag(true)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                .padding([.horizontal, .bottom], AmgiSpacing.sm)
                .accessibilityIdentifier("exam.own")
                SlidePages(model: showsQuestions ? model : answers)
            }
        } else {
            SlidePages(model: model)
        }
    }

    @ViewBuilder
    private var solutionSide: some View {
        if let solution {
            SlidePages(model: solution)
        } else {
            ContentUnavailableView {
                Label(L("No Solution Yet"), systemImage: "doc.questionmark")
            } description: {
                Text("Choose the document with the answers, or give yourself points without it.", bundle: .module)
            } actions: {
                Button(L("Choose the Solution…")) { choosesSolution = true }
                    .buttonStyle(.amgiProminent)
            }
        }
    }

    private func loadSolution() async {
        guard let file = files.contents(of: run.subject).documents.first(where: { $0.id == run.exam.solution }) else {
            solution = nil
            places = [:]
            return
        }
        let new = DocumentModel(file: file, folder: files.writing(on: file, of: run.subject), subject: run.subject.id)
        new.keepsPlace = false
        new.setMode(.read)
        solution = new
        let outline = await ExamPages.outline(of: file.url)
        guard !Task.isCancelled else { return }
        places = outline.pages(of: run.exam.questions.map(\.title))
        showQuestion()
    }

    private func findAnswers() async {
        guard let answers = model.answers else { return }
        let outline = await ExamPages.outline(of: answers.file.url)
        guard !Task.isCancelled else { return }
        answerPlaces = outline.pages(of: run.exam.questions.map(\.title))
        showQuestion()
    }

    /// All sheets go to the question, when they have it too.
    private func showQuestion() {
        guard let question = run.question else { return }
        model.show(page: question.page)
        if let page = answerPlaces[question.title] { model.answers?.show(page: page) }
        if let page = places[question.title] { solution?.show(page: page) }
    }
}

private extension View {
    func sheetErrors(of model: DocumentModel, _ run: ExamRun) -> some View {
        subjectError(Binding(
            get: { model.saveError ?? model.answers?.saveError ?? run.error },
            set: { _ in
                (model.saveError, run.error) = (nil, nil)
                model.answers?.saveError = nil
            }
        ))
    }
}

private struct SolutionPicker: View {
    let documents: [SubjectFile]
    let chosen: SubjectFile.ID?
    let onChoose: (SubjectFile?) -> Void

    @State private var search = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private var found: [SubjectFile] {
        search.isEmpty ? documents : documents.filter { $0.name.localizedStandardContains(search) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(nil, L("None"))
                    ForEach(found) { row($0, $0.name) }
                }
                .groupedRows()
            }
            .groupedPage()
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle(L("Solution"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } } }
        }
    }

    private func row(_ file: SubjectFile?, _ title: String) -> some View {
        Button {
            onChoose(file)
            dismiss()
        } label: {
            HStack {
                Text(title).foregroundStyle(palette.textPrimary)
                Spacer(minLength: 0)
                if file?.id == chosen { Image(systemName: "checkmark").foregroundStyle(palette.accent) }
            }
        }
    }
}
