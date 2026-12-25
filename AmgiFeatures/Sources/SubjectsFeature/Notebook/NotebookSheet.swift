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
    /// Without a name it is only a small sign.
    var name: String?

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { space in
            let back = max(space.size.width * 0.1, 2)
            tint.color(in: scheme)
                .overlay(alignment: .leading) {
                    palette.textPrimary.opacity(0.18).frame(width: back)
                }
                .overlay {
                    if let name, !name.isEmpty {
                        Text(name)
                            .amgiFont(.captionBold)
                            .foregroundStyle(palette.textPrimary)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .padding(.horizontal, AmgiSpacing.sm)
                            .padding(.vertical, AmgiSpacing.xs)
                            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiSpacing.xs))
                            .padding(.leading, back + AmgiSpacing.sm)
                            .padding(.trailing, AmgiSpacing.sm)
                    }
                }
                .clipShape(.rect(cornerRadius: name == nil ? AmgiSpacing.xs : AmgiRadius.small))
        }
        .aspectRatio(PaperLayout.pageWidth / NotebookPage.sheetHeight, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// A board in a folder: wide, without a back.
struct BoardCover: View {
    let tint: FolderTint

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        tint.color(in: scheme)
            .overlay {
                Image(systemName: "scribble.variable")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(palette.textPrimary)
                    .padding(AmgiSpacing.xs)
            }
            .aspectRatio(4 / 3, contentMode: .fit)
            .clipShape(.rect(cornerRadius: AmgiSpacing.xs))
            .accessibilityHidden(true)
    }
}

/// Makes a notebook or a board, or changes the cover of one.
struct NotebookSheet: View {
    enum Purpose {
        /// `folder` is where it will be.
        case new(folder: String)
        case cover(name: String)
    }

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
    private let isBoard: Bool

    init(purpose: Purpose, notebook: Notebook = .new(), onDone: @escaping (_ name: String, Notebook) -> Void) {
        self.purpose = purpose
        self.onDone = onDone
        isBoard = notebook.isBoard
        _notebook = State(initialValue: notebook)
        _lastPaper = AppStorage(notebook.isBoard ? "subjects.newBoardPaper" : "subjects.newPaper")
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
                            BoardCover(tint: notebook.cover).frame(maxHeight: 110)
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
                        Text(isBoard
                            ? L("A board has no pages. It is one large free paper for ideas, drawings and pieces of slides.")
                            : L("You can change the paper of every page later."))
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
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? (isBoard ? L("Make Board") : L("Make Notebook")) : L("Save"), action: save)
                        .disabled(!canSave)
                        .accessibilityIdentifier("notebook.save")
                }
            }
        }
        .onAppear(perform: start)
    }

    private var title: String {
        guard isNew else { return isBoard ? L("Colour of the Board") : L("Cover and Colour") }
        return isBoard ? L("New Board") : L("New Notebook")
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

private struct TintButton: View {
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
