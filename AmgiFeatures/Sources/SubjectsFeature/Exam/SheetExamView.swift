//
//  SheetExamView.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// An exam or a worksheet of the folder: first with the clock, then beside
/// its solution.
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
            // What is written lies in the folder of this try.
            if model == nil { model = DocumentModel(file: sheet, folder: run.place.folder, subject: run.subject.id) }
        }
        .onDisappear { model?.save() }
    }

    private func close() {
        model?.save()
        run.save()
        onClose()
    }
}

/// While it is written. No cards, no maps and no solution here.
private struct SheetExamWriting: View {
    let run: ExamRun
    let model: DocumentModel
    let onClose: () -> Void

    @State private var isPaused = false
    @State private var asksToHandIn = false
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        SlidePages(model: model)
            .ignoresSafeArea(edges: .bottom)
            .background(palette.background)
            .overlay { if isPaused { ExamBreak { isPaused = false } } }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .examClock(run, tools: model.tools, isPaused: $isPaused, onHandIn: handIn)
            .onChange(of: scenePhase) { _, phase in if phase != .active { model.save() } }
            .confirmationDialog(L("Hand in now?"), isPresented: $asksToHandIn, titleVisibility: .visible) {
                Button(L("Hand In"), action: handIn)
                Button(L("Stop Without Handing In")) {
                    run.handIn(isStopped: true)
                    model.save()
                }
            } message: {
                Text("\(ExamText.left(run)) Then you see the solution beside your sheet.", bundle: .module)
            }
            .subjectError(Binding(get: { model.saveError ?? run.error }, set: { _ in (model.saveError, run.error) = (nil, nil) }))
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L("Close"), systemImage: "xmark", action: onClose).labelStyle(.iconOnly)
                .accessibilityHint(L("The clock stands still until you come back"))
        }
        if sizeClass != .compact {
            ToolbarItem(placement: .topBarLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.file.name).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary).lineLimit(1)
                    Text("Page \(model.currentPage + 1) of \(model.pageCount)", bundle: .module)
                        .amgiFont(.micro, .monospacedDigits)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
        ToolbarItem(placement: .principal) { ExamClockLabel(run: run) { isPaused = true } }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Group {
                Button(L("Undo"), systemImage: "arrow.uturn.backward") { model.undo() }
                if sizeClass != .compact {
                    Button(L("Pens"), systemImage: model.tools.showsPalette ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle") {
                        model.tools.togglePalette()
                    }
                }
                menu
            }
            .disabled(isPaused)
            Button(L("Hand In")) { asksToHandIn = true }
                .accessibilityIdentifier("exam.handIn")
        }
    }

    private var menu: some View {
        Menu {
            if !run.exam.questions.isEmpty {
                Menu(L("Go to a Question"), systemImage: "list.number") {
                    ForEach(run.exam.questions) { question in
                        Button { model.show(page: question.page) } label: {
                            Text(verbatim: "\(question.title), \(question.points.pointsText)")
                        }
                    }
                }
            }
            Button(L("Add Space Below Page"), systemImage: "rectangle.bottomhalf.inset.filled") { model.addSpace(below: model.currentPage) }
            Button(L("Redo"), systemImage: "arrow.uturn.forward") { model.redo() }
            if sizeClass == .compact { Button(L("Pens"), systemImage: "pencil.tip.crop.circle") { model.tools.togglePalette() } }
            Toggle(isOn: Binding(get: { model.tools.allowsFinger }, set: { model.tools.setAllowsFinger($0) })) {
                Label(L("Draw with Finger"), systemImage: "hand.draw")
            }
        } label: {
            Label(L("More"), systemImage: "ellipsis")
        }
        .accessibilityIdentifier("exam.more")
    }

    private func handIn() {
        model.save()
        run.handIn()
    }
}

/// The own sheet beside the solution. It can still be written on, to correct
/// it with another colour.
private struct SheetExamCheck: View {
    private enum Side: Hashable { case mine, solution }

    let run: ExamRun
    let model: DocumentModel
    let files: SubjectFiles
    let onClose: () -> Void

    @State private var solution: DocumentModel?
    /// Where the questions are in the solution.
    @State private var places: [String: Int] = [:]
    @State private var side = Side.mine
    @State private var showsPoints = false
    @State private var choosesSolution = false
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        sides
            .background(palette.background)
            .safeAreaInset(edge: .bottom, spacing: 0) { ExamPointsBar(run: run) { showsPoints = true } }
            .navigationTitle(model.file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(L("Undo"), systemImage: "arrow.uturn.backward") { model.undo() }
                    Button(L("Pens"), systemImage: "pencil.tip.crop.circle") { model.tools.togglePalette() }
                    Button(solution == nil ? L("Choose the Solution…") : L("Another Solution…"), systemImage: "doc.badge.gearshape") {
                        choosesSolution = true
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done"), action: onClose).accessibilityIdentifier("exam.done")
                }
            }
            .task(id: run.exam.solution) { await loadSolution() }
            .onChange(of: run.open) { showQuestion() }
            .sheet(isPresented: $showsPoints) { ExamPointsSheet(run: run) }
            .sheet(isPresented: $choosesSolution) {
                SolutionPicker(documents: files.contents(of: run.subject).documents, chosen: run.exam.solution) { run.setSolution($0) }
            }
            .subjectError(Binding(get: { model.saveError ?? run.error }, set: { _ in (model.saveError, run.error) = (nil, nil) }))
    }

    @ViewBuilder
    private var sides: some View {
        if sizeClass == .compact {
            VStack(spacing: 0) {
                Picker(L("Show"), selection: $side) {
                    Text("My Sheet", bundle: .module).tag(Side.mine)
                    Text("Solution", bundle: .module).tag(Side.solution)
                }
                .pickerStyle(.segmented)
                .padding(AmgiSpacing.md)
                if side == .mine { SlidePages(model: model) } else { solutionSide }
            }
        } else {
            GeometryReader { space in
                let isWide = space.size.width > space.size.height
                let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    part(L("My Sheet")) { SlidePages(model: model) }
                    Divider()
                    part(solution.map { L("Solution: \($0.file.name)") } ?? L("Solution")) { solutionSide }
                }
            }
        }
    }

    private func part(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .padding(.vertical, AmgiSpacing.sm)
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    .buttonStyle(.borderedProminent)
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
        places = Dictionary(outline.exercises.map { ($0.title, $0.page) }, uniquingKeysWith: { first, _ in first })
        showQuestion()
    }

    /// Both sides go to the question, when the solution names it too.
    private func showQuestion() {
        guard let question = run.question else { return }
        model.show(page: question.page)
        if let page = places[question.title] { solution?.show(page: page) }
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
