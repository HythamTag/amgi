//
//  SecondFileView.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import Handwriting
import SwiftUI
import Theme
import UI

/// The second file with its name above it.
struct SecondFilePanel: View {
    @Bindable var model: DocumentModel
    let place: FilePlace
    let onStudy: ((DeckID) -> Void)?
    /// Shows another file here.
    let onChoose: () -> Void
    let onClose: () -> Void

    @State private var actions: DocumentActions
    @Environment(\.palette) private var palette

    init(
        model: DocumentModel, place: FilePlace, message: DocumentMessage, onStudy: ((DeckID) -> Void)?,
        onOpen: @escaping (DocumentModel) -> Void, onChoose: @escaping () -> Void, onClose: @escaping () -> Void
    ) {
        self.model = model
        self.place = place
        self.onStudy = onStudy
        self.onChoose = onChoose
        self.onClose = onClose
        _actions = State(initialValue: DocumentActions(model, message: message, onOpen: onOpen))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.isLocked {
                PDFPasswordView(model: model)
            } else if model.pageCount == 0 {
                ContentUnavailableView(L("This PDF can't be opened"), systemImage: "doc.questionmark")
            } else {
                DocumentPane(model: model, actions: actions, isRoomy: false, onStudy: onStudy) { model.found = nil }
            }
        }
        .background(palette.background)
        .slideColour(of: model)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("second.panel")
        .subjectError($model.saveError)
        .subjectError(Binding(get: { model.cards?.error }, set: { model.cards?.error = $0 }))
    }

    private var header: some View {
        HStack(spacing: AmgiSpacing.sm) {
            if let origin = model.origin {
                Button { model.host?.show(second: origin) } label: {
                    Image(systemName: "chevron.backward")
                        .amgiFont(.bodyEmphasis)
                        .frame(minWidth: 32, minHeight: 44)
                        .contentShape(.rect)
                }
                .foregroundStyle(palette.accent)
                .accessibilityLabel(L("Back to \(origin.file.name)"))
                .accessibilityIdentifier("second.back")
            }
            Button(action: onChoose) {
                HStack(spacing: AmgiSpacing.xs) {
                    Text(model.nameOfMap ?? model.file.shortName)
                        .amgiFont(.bodyEmphasis)
                        .lineLimit(1)
                    Image(systemName: "chevron.down").imageScale(.small)
                }
                .foregroundStyle(palette.textPrimary)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // The file can be held here too.
            .highPriorityGesture(drag)
            .accessibilityHint(L("Shows another file here"))
            .accessibilityIdentifier("second.choose")
            Spacer(minLength: 0)
            if !model.isLocked, !model.isBoard {
                Text(model.pageTitle)
                    .amgiFont(.caption, .monospacedDigits)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .layoutPriority(1)
                    .allowsHitTesting(false)
            }
            sides
            PanelCloseButton(L("Close the Second File"), action: onClose)
                .accessibilityIdentifier("second.close")
        }
        .padding(.leading, AmgiSpacing.lg)
        .padding(.trailing, AmgiSpacing.sm)
        .background {
            palette.surface
                .overlay { WindowGrip(isWriting: { [model] in model.tools.isWriting }, onHand: place.onHand) }
                .overlay(alignment: .top) {
                    // It says that this can be held. Below the other file the
                    // grip of the line is there already.
                    if place.side != .bottom {
                        Capsule().fill(palette.textTertiary).frame(width: 36, height: 4).padding(.top, AmgiSpacing.xs).allowsHitTesting(false)
                    }
                }
                .accessibilityIdentifier("second.grip")
        }
    }

    /// Holding the bar and pulling it to another edge does the same.
    private var sides: some View {
        Menu {
            Section(L("Place")) {
                ForEach(FileSide.allCases) { side in
                    Toggle(isOn: Binding(get: { side == place.side }, set: { _ in place.onChoose(side) })) {
                        Label(side.label, systemImage: side.symbol)
                    }
                }
            }
        } label: {
            Image(systemName: place.side.symbol)
                .foregroundStyle(palette.accent)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(L("Place"))
        .accessibilityValue(place.side.label)
        .accessibilityIdentifier("second.place")
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { place.onHand(.move($0.translation, at: $0.location, isDone: false)) }
            .onEnded { place.onHand(.move($0.translation, at: $0.location, isDone: true)) }
    }
}

/// The files of the folder that can lie beside this one, with those that fit
/// it first.
struct SecondFilePicker: View {
    let model: DocumentModel
    let onChoose: (SubjectFile) -> Void

    @State private var contents: SubjectContents?
    @State private var fitting: [SubjectFile] = []
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty { section(L("Fits This File"), fitting) }
                section(L("Slides and Sheets"), contents?.documents ?? [])
                section(L("My Own"), contents?.notebooks ?? [])
            }
            .groupedPage()
            .overlay { if let contents { nothing(contents) } }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle(L("Second File"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } } }
        }
        .onAppear {
            let new = model.secondFiles()
            fitting = model.fitting(in: new)
            contents = new
        }
    }

    @ViewBuilder
    private func nothing(_ contents: SubjectContents) -> some View {
        if contents.all.isEmpty {
            ContentUnavailableView(L("This is the only file in its folder"), systemImage: "folder")
        } else if found(contents.all).isEmpty {
            ContentUnavailableView.search(text: search)
        }
    }

    private func found(_ files: [SubjectFile]) -> [SubjectFile] {
        search.isEmpty ? files : files.filter { $0.name.localizedStandardContains(search) }
    }

    @ViewBuilder
    private func section(_ title: String, _ files: [SubjectFile]) -> some View {
        let files = found(files)
        if !files.isEmpty {
            Section(title) { ForEach(files) { row($0) } }
                .groupedRows()
        }
    }

    private func row(_ file: SubjectFile) -> some View {
        Button {
            dismiss()
            onChoose(file)
        } label: {
            HStack {
                Label {
                    Text(file.name).foregroundStyle(palette.textPrimary)
                } icon: {
                    Image(systemName: file.kind?.symbol ?? "doc.richtext").foregroundStyle(palette.accent)
                }
                Spacer(minLength: 0)
                if file.id == model.second?.file.id { Image(systemName: "checkmark").foregroundStyle(palette.accent) }
            }
            .contentShape(.rect)
        }
        .accessibilityIdentifier("second.file.\(file.name)")
    }
}
