//
//  SecondFileView.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme
import UI

/// How much of the screen the first of two files gets.
enum FileShare {
    static let key = "subjects.second.share"
    static let half = 0.5

    /// Neither gets too small, and half and half is easy to hit.
    static func near(_ share: Double) -> Double {
        let share = min(max(share, 0.3), 0.7)
        return (share - half).magnitude < 0.03 ? half : share
    }

    /// What the second takes away from the first, on the right or below.
    static func room(of share: Double, in size: CGSize) -> EdgeInsets {
        let rest = 1 - near(share)
        return size.width > size.height
            ? EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: size.width * rest)
            : EdgeInsets(top: 0, leading: 0, bottom: size.height * rest, trailing: 0)
    }
}

/// Two things with a line between them that can be moved: two files, or the
/// slides and their video. Without the second, the first has all the room.
struct FileSplit<First: View, Second: View>: View {
    let size: CGSize
    let hasSecond: Bool
    /// Read aloud, such as "Room for the Two Files".
    let name: String
    let handleID: String
    @Binding var share: Double
    @ViewBuilder let first: First
    @ViewBuilder let second: Second

    @GestureState private var moved: CGFloat = 0
    @Environment(\.palette) private var palette

    private var isWide: Bool { size.width > size.height }
    private var length: CGFloat { isWide ? size.width : size.height }

    var body: some View {
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let room = FileShare.room(of: share, in: size)
        layout {
            first
            if hasSecond {
                Divider()
                second.frame(width: isWide ? room.trailing : nil, height: isWide ? nil : room.bottom)
            }
        }
        .overlay(alignment: .topLeading) { if hasSecond { handle } }
    }

    /// The pages stay as they are until it is let go: they are drawn anew for
    /// every width.
    private var handle: some View {
        let place = length * FileShare.near(share + (length > 0 ? moved / length : 0))
        return ZStack {
            if moved != 0 {
                Rectangle().fill(palette.accent).frame(width: isWide ? 2 : size.width, height: isWide ? size.height : 2)
            }
            Capsule()
                .fill(moved == 0 ? palette.textTertiary : palette.accent)
                .frame(width: isWide ? 5 : 44, height: isWide ? 44 : 5)
                .padding(AmgiSpacing.sm)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .updating($moved) { value, moved, _ in moved = isWide ? value.translation.width : value.translation.height }
                        .onEnded { value in
                            guard length > 0 else { return }
                            share = FileShare.near(share + (isWide ? value.translation.width : value.translation.height) / length)
                        }
                )
        }
        .position(x: isWide ? place : size.width / 2, y: isWide ? size.height / 2 : place)
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue(Text(FileShare.near(share), format: .percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in share = FileShare.near(share + (direction == .increment ? 0.1 : -0.1)) }
        .accessibilityIdentifier(handleID)
    }
}

/// The second file with its name above it.
struct SecondFilePanel: View {
    @Bindable var model: DocumentModel
    let onStudy: ((DeckID) -> Void)?
    /// Shows another file here.
    let onChoose: () -> Void
    let onClose: () -> Void

    @State private var actions: DocumentActions
    @Environment(\.palette) private var palette

    init(
        model: DocumentModel, message: DocumentMessage, onStudy: ((DeckID) -> Void)?, onOpen: @escaping (DocumentModel) -> Void,
        onChoose: @escaping () -> Void, onClose: @escaping () -> Void
    ) {
        self.model = model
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
            .accessibilityHint(L("Shows another file here"))
            .accessibilityIdentifier("second.choose")
            Spacer(minLength: 0)
            if !model.isLocked, !model.isBoard {
                Text("Page \(model.currentPage + 1) of \(model.pageCount)", bundle: .module)
                    .amgiFont(.caption, .monospacedDigits)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            PanelCloseButton(L("Close the Second File"), action: onClose)
                .accessibilityIdentifier("second.close")
        }
        .padding(.leading, AmgiSpacing.lg)
        .padding(.trailing, AmgiSpacing.sm)
        .background(palette.surface)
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
