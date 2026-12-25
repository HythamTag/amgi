//
//  PaperPanel.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// Changes the paper while the page behind it shows the result.
struct PaperPanel: View {
    enum Tab: Hashable { case paper, templates }

    let model: DocumentModel
    /// The page that was open when the panel came.
    let page: Int
    let onError: (any Error) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var tab = Tab.paper
    @State private var paper: Paper
    @State private var scope: PaperScope
    /// All papers as they were. Another scope starts from here.
    @State private var before: Notebook

    init(model: DocumentModel, page: Int, onError: @escaping (any Error) -> Void) {
        self.model = model
        self.page = page
        self.onError = onError
        let notebook = model.index.notebook ?? Notebook()
        _before = State(initialValue: notebook)
        // A board has only one page.
        _scope = State(initialValue: notebook.isBoard ? .notebook : .page)
        _paper = State(initialValue: notebook.pages.indices.contains(page) ? notebook.pages[page].paper : notebook.paper)
    }

    private var isPrinted: Bool {
        guard let pages = model.index.notebook?.pages, pages.indices.contains(page) else { return false }
        return pages[page].print != nil
    }

    var body: some View {
        VStack(spacing: AmgiSpacing.lg) {
            HStack {
                Text("Paper", bundle: .module)
                    .amgiFont(.sectionHeading)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(L("Done")) { dismiss() }
                    .amgiFont(.bodyEmphasis)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("paper.done")
            }
            if !model.isBoard {
                Picker(L("Show"), selection: $tab) {
                    Text("Paper", bundle: .module).tag(Tab.paper)
                    Text("Templates", bundle: .module).tag(Tab.templates)
                }
                .pickerStyle(.segmented)
            }
            switch tab {
            case .paper: choices
            case .templates: TemplatePicker(model: model, page: page, paper: paper, onDone: { dismiss() }, onError: onError)
            }
        }
        .padding(AmgiSpacing.lg)
        .frame(minWidth: 340, idealWidth: 400, maxWidth: 560)
        .background(palette.surfaceElevated)
        .onChange(of: paper) { apply() }
        .onChange(of: scope) { apply() }
    }

    private var choices: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                if isPrinted, scope == .page { printedNote }
                PaperPicker(paper: $paper, patterns: model.isBoard ? PaperPattern.forBoards : PaperPattern.allCases)
                    .disabled(isPrinted && scope == .page)
                if !model.isBoard {
                    Divider()
                    scopes
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var scopes: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text("Use It For", bundle: .module)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
                .accessibilityAddTraits(.isHeader)
            Picker(L("Use It For"), selection: $scope) {
                ForEach(PaperScope.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("paper.scope")
        }
    }

    /// A picture hides the paper below it.
    private var printedNote: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            Text("This page is a picture or a page of a PDF.", bundle: .module)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
            Button(L("Use Paper Instead, Keep My Writing")) {
                model.setPrint(NotebookPage(paper: paper), on: page)
                before = model.index.notebook ?? before
            }
            .amgiFont(.bodyEmphasis)
            .frame(minHeight: 44)
        }
    }

    private func apply() { model.setPaper(paper, for: scope, page: page, from: before) }
}

extension PaperScope {
    var label: String {
        switch self {
        case .page: L("This Page")
        case .notebook: L("This Notebook")
        case .newPages: L("All New Pages")
        }
    }
}
