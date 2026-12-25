//
//  PutOnMapSheet.swift
//  SubjectsFeature
//

import PDFKit
import PencilKit
import SwiftUI
import Theme
import UI
import UIKit

/// Puts a piece of a page on a map: its name, which map, and below which box.
struct PutOnMapSheet: View {
    /// What the message afterwards needs.
    struct Done {
        let map: SubjectFile
        let box: UUID
    }

    let model: DocumentModel
    let maps: SubjectMaps
    let piece: Piece
    /// Stands above the picture of the piece.
    var summary: SummaryModel?
    let onDone: (Done) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @State private var picture: UIImage?
    @State private var name = ""
    @State private var all: [SubjectMaps.Closed] = []
    /// `nil` for a new one.
    @State private var chosen: String?
    @State private var newName = ""
    @State private var parent: UUID?
    @State private var error: String?
    /// The steps that were written beside this piece.
    @State private var derivation: Derivation?
    @State private var takesDerivation = true
    @State private var pictures = FormulaPage()
    @State private var isSaving = false
    @AppStorage("subjects.lastMap") private var lastMap = ""

    private var map: SubjectMaps.Closed? { all.first { $0.id == chosen } }
    private var source: PageItem.Source { model.source(of: piece) }
    private var canSave: Bool { picture != nil && !isSaving && (map != nil || SubjectFiles.cleaned(newName) != nil) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Group {
                        if let picture {
                            Image(uiImage: picture).resizable().scaledToFit().accessibilityLabel(L("The piece you looped"))
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 80, maxHeight: 200)
                    TextField(L("Name, such as “Baseline”"), text: $name)
                        .accessibilityIdentifier("map.put.name")
                    if let derivation {
                        Toggle(isOn: $takesDerivation) {
                            Label(L("With “\(model.title(of: derivation))”"), systemImage: "scroll")
                        }
                        .accessibilityIdentifier("map.put.derivation")
                    }
                } footer: {
                    if derivation != nil {
                        Text("The box gets one line for it. A tap there opens the slide with the derivation beside it.", bundle: .module)
                    }
                }
                .groupedRows()
                Section {
                    Picker(L("Map"), selection: $chosen) {
                        ForEach(all) { Text($0.file.name).tag(Optional($0.id)) }
                        Text("New Map", bundle: .module).tag(String?.none)
                    }
                    .accessibilityIdentifier("map.put.map")
                    if chosen == nil {
                        TextField(L("Name of the new map"), text: $newName)
                    }
                }
                .groupedRows()
                if let map { boxes(of: map.map) }
            }
            .groupedPage()
            // Draws the formulas of the summary. Nobody has to see that.
            .background { if summary != nil { FormulaWebView(page: pictures).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true) } }
            .navigationTitle(L("Put on the Map"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Put On")) { Task { await save() } }
                        .disabled(!canSave)
                        .accessibilityIdentifier("map.put.done")
                }
            }
        }
        .task {
            load()
            picture = await model.picture(page: piece.page, rect: piece.rect)
            if picture == nil { error = L("The picture of this piece couldn't be made. Loop it once more.") }
        }
        .onChange(of: chosen) { parent = map?.map.parent(for: source) }
        .subjectError($error)
    }

    private func boxes(of map: MindMap) -> some View {
        Section {
            ForEach(map.rows(all: true), id: \.box.id) { row in
                Button { parent = row.box.id } label: {
                    HStack(spacing: AmgiSpacing.md) {
                        Circle().fill(map.tint(of: row.box.id).color(in: scheme)).frame(width: 10, height: 10).accessibilityHidden(true)
                        Text(row.box.title.isEmpty ? L("No Name") : row.box.title)
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if parent == row.box.id { Image(systemName: "checkmark").foregroundStyle(palette.accent).accessibilityHidden(true) }
                    }
                    .padding(.leading, CGFloat(min(row.level, 6)) * AmgiSpacing.lg)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(parent == row.box.id ? .isSelected : [])
            }
        } header: {
            Text("Under", bundle: .module)
        }
        .groupedRows()
    }

    private func load() {
        // An open map has more on it than its file.
        model.openDocuments.forEach { $0.save() }
        all = maps.all()
        name = model.words(in: piece) ?? ""
        newName = model.file.name
        derivation = model.writtenDerivation(at: piece)
        let document = model.identity
        chosen = (all.first { $0.map.about?.document == document } ?? all.first { $0.file.url.path == lastMap } ?? all.first)?.id
        parent = map?.map.parent(for: source)
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            guard let data = picture?.pngData(), let made = ItemPicture.made(from: data) else { throw SubjectFileError.noPicture(name) }
            let source = source
            model.save()
            let file = try map?.file ?? maps.create(newName) { _ in }
            let picture = try maps.folder(of: file).addItemFile(made.data, kind: "picture", type: "jpg")
            var box = MapBox(
                title: name.trimmingCharacters(in: .whitespacesAndNewlines),
                parts: [MapPart(.picture(file: picture, source: source), size: made.size)]
            )
            box.slide = source
            if let summary { box.parts = try await summary.parts(pictures: pictures, folder: maps.folder(of: file)) + box.parts }
            if let derivation, takesDerivation {
                var place = source
                place.derivation = derivation.id
                box.parts.append(MapPart(.derivation(id: UUID(), title: derivation.title, source: place)))
            }
            let parent = parent
            try model.change(file, of: maps) { $0.add(box, under: parent ?? $0.middle.id) }
            lastMap = file.url.path
            dismiss()
            onDone(Done(map: file, box: box.id))
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension DocumentModel {
    /// A map that waits below this document changes itself, any other one on
    /// disk.
    func change(_ file: SubjectFile, of maps: SubjectMaps, _ change: (inout MindMap) -> Void) throws {
        if let open = openDocuments.first(where: { $0.file.url == file.url })?.map {
            open.change(change)
        } else {
            try maps.change(file, change)
        }
    }

    func writtenDerivation(at piece: Piece) -> Derivation? {
        index.sortedDerivations.first { $0.page == piece.page && $0.rect.intersects(piece.rect) && !drawing(for: .derivation($0.id)).strokes.isEmpty }
    }

    /// The printed words of a piece, when they are short enough for a name.
    func words(in piece: Piece) -> String? {
        guard let page = document?.page(at: piece.page), let rect = page.pdfRect(piece.rect) else { return nil }
        let words = LectureOutline.clean(page.selection(for: rect)?.string ?? "")
        return words.isEmpty || words.count > 60 || !words.contains(where: \.isLetter) ? nil : words
    }
}
