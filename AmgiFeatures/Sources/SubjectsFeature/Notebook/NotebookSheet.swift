//
//  NotebookSheet.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// The front of a notebook, as it lies in a folder.
struct NotebookCover: View {
    let tint: FolderTint
    /// Without one there is an empty label on it.
    var name: String?

    var body: some View {
        GeometryReader { space in
            let width = space.size.width, back = max(width * 0.1, 2)
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: width * 0.03, bottomLeadingRadius: width * 0.03,
                bottomTrailingRadius: width * 0.08, topTrailingRadius: width * 0.08, style: .continuous
            )
            ZStack(alignment: .topLeading) {
                tint.cover
                BookLook.spine.frame(width: back)
                if let name, !name.isEmpty {
                    Text(name)
                        .amgiFont(.coverTitle)
                        .foregroundStyle(BookLook.print)
                        .multilineTextAlignment(.leading)
                        .lineLimit(4)
                        .minimumScaleFactor(0.7)
                        .padding([.top, .trailing], AmgiSpacing.md)
                        .padding(.leading, back + AmgiSpacing.md)
                } else {
                    BookLook.print.opacity(0.92)
                        .frame(width: width * 0.5, height: width * 0.24)
                        .offset(x: width * 0.32, y: width * 0.24)
                }
            }
            .clipShape(shape)
            .amgiChromeShadow(shape, radius: 7, y: 4, opacity: 0.2)
        }
        .aspectRatio(PaperLayout.pageWidth / NotebookPage.sheetHeight, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// A board or a map before it is made: wide, without a back.
struct BoardCover: View {
    let tint: FolderTint
    var kind = NotebookKind.board

    private static let shape = RoundedRectangle(cornerRadius: AmgiSpacing.sm, style: .continuous)

    var body: some View {
        Self.shape
            .fill(tint.cover)
            .overlay {
                Image(systemName: kind.symbol)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(BookLook.print.opacity(0.85))
                    .padding(AmgiSpacing.xl)
            }
            .aspectRatio(4 / 3, contentMode: .fit)
            .amgiChromeShadow(Self.shape, radius: 7, y: 4, opacity: 0.2)
            .accessibilityHidden(true)
    }
}

/// Makes a notebook, a board or a map, or changes the cover of one.
struct NotebookSheet: View {
    enum Purpose {
        /// `folder` is where it will be.
        case new(folder: String)
        case cover(name: String)
    }

    let kind: NotebookKind
    let purpose: Purpose
    let onDone: (_ name: String, Notebook) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var name = ""
    @State private var notebook: Notebook
    @State private var showsAllPapers = false
    @FocusState private var isNaming: Bool

    /// The paper of the last notebook is the first choice for the next one.
    @AppStorage private var lastPaper: Data?

    /// The four that most notebooks have. The others are one tap away.
    private var usual: [PaperPattern] { isBoard ? PaperPattern.forBoards : [.empty, .lines, .squares, .dots] }
    private var isBoard: Bool { kind != .pages }

    init(kind: NotebookKind, purpose: Purpose, notebook: Notebook = .new(), onDone: @escaping (_ name: String, Notebook) -> Void) {
        self.kind = kind
        self.purpose = purpose
        self.onDone = onDone
        _notebook = State(initialValue: notebook)
        let place = switch kind {
        case .pages: "subjects.newPaper"
        case .board: "subjects.newBoardPaper"
        case .map: "subjects.newMapPaper"
        }
        _lastPaper = AppStorage(place)
    }

    private var isNew: Bool { if case .new = purpose { true } else { false } }
    private var shownName: String {
        if case .cover(let name) = purpose { return name }
        return name
    }

    private var canSave: Bool { !isNew || SubjectFiles.cleaned(name) != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Group {
                        if isBoard {
                            BoardCover(tint: notebook.cover, kind: kind).frame(maxHeight: 110)
                        } else {
                            NotebookCover(tint: notebook.cover, name: shownName).frame(maxHeight: 190)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(palette.background)
                    if isNew {
                        TextField(L("Name"), text: $name)
                            .focused($isNaming)
                            .submitLabel(.done)
                            .onSubmit(save)
                            .accessibilityIdentifier("notebook.name")
                    }
                    colours
                } footer: {
                    if case .new(let folder) = purpose { Text("It comes into the folder “\(folder)”.", bundle: .module) }
                }
                .groupedRows()
                if isNew {
                    Section {
                        papers
                        DisclosureGroup(L("Colour, Distance and More"), isExpanded: $showsAllPapers) {
                            PaperPicker(paper: $notebook.paper, patterns: isBoard ? usual : PaperPattern.allCases)
                                .padding(.vertical, AmgiSpacing.sm)
                        }
                    } header: {
                        Text("Paper", bundle: .module)
                    } footer: {
                        Text(kind.about)
                    }
                    .groupedRows()
                }
                if !isBoard {
                    Section {
                        Toggle(L("New pages come by themselves"), isOn: $notebook.growsByItself)
                    } footer: {
                        Text("When you reach the end of the last page, the next one is already there.", bundle: .module)
                    }
                    .groupedRows()
                }
            }
            .groupedPage()
            .navigationTitle(isNew ? kind.newTitle : kind.colourTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? kind.makeTitle : L("Save"), action: save)
                        .disabled(!canSave)
                        .accessibilityIdentifier("notebook.save")
                }
            }
        }
        .onAppear(perform: start)
    }

    private func start() {
        guard isNew else { return }
        isNaming = true
        if let lastPaper, let paper = try? JSONDecoder().decode(Paper.self, from: lastPaper) { notebook.paper = paper }
    }

    private var papers: some View {
        HStack(alignment: .top, spacing: AmgiSpacing.md) {
            ForEach(usual) { pattern in
                PaperTile(title: pattern.label, isChosen: notebook.paper.pattern == pattern, height: 84) {
                    notebook.paper.choose(pattern)
                } picture: {
                    PaperPreview(paper: preview(pattern), part: 0.3)
                }
                .accessibilityIdentifier("notebook.paper.\(pattern.rawValue)")
            }
        }
        .padding(.vertical, AmgiSpacing.xs)
    }

    private func preview(_ pattern: PaperPattern) -> Paper {
        var shown = notebook.paper
        shown.choose(pattern)
        return shown
    }

    private var colours: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 0)], spacing: 0) {
            ForEach(FolderTint.allCases) { TintButton(tint: $0, chosen: $notebook.coverName) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Cover"))
    }

    private func save() {
        guard canSave else { return }
        if isNew {
            lastPaper = try? JSONEncoder().encode(notebook.paper)
            notebook.pages = [isBoard ? .board(paper: notebook.paper) : NotebookPage(paper: notebook.paper)]
        }
        dismiss()
        onDone(name, notebook)
    }
}

/// One colour to choose.
struct TintButton: View {
    let tint: FolderTint
    @Binding var chosen: String

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    private var isChosen: Bool { chosen == tint.rawValue }

    var body: some View {
        Button { chosen = tint.rawValue } label: {
            Circle()
                .fill(tint.color(in: scheme))
                .frame(width: 30, height: 30)
                .overlay { if isChosen { Circle().stroke(palette.accent, lineWidth: 2.5).padding(-4) } }
                .frame(width: 40, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tint.label)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
