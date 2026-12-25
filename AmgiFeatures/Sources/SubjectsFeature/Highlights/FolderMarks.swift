//
//  FolderMarks.swift
//  SubjectsFeature
//

import Foundation
import PencilKit
import SwiftUI
import Theme
import UI
import UIKit

extension SubjectFiles {
    /// A term has dozens of documents, each with its own file to read.
    @concurrent
    func allMarks(in documents: [SubjectFile], of subject: Subject) async -> [(file: SubjectFile, marks: [Mark])] {
        marks(in: documents, of: subject)
    }

    /// Everything worth finding again, by document.
    func marks(in documents: [SubjectFile], of subject: Subject) -> [(file: SubjectFile, marks: [Mark])] {
        documents.compactMap { file in
            let marks = writing(on: file, of: subject).loadIndex().marks
            return marks.isEmpty ? nil : (file, marks)
        }
    }
}

/// The highlights, derivations and covered pieces of all lectures of a folder.
struct FolderMarksSheet: View {
    let subject: Subject
    let files: SubjectFiles
    let all: [(file: SubjectFile, marks: [Mark])]
    /// The sheet is closed by then.
    let onOpen: (SubjectFile, Mark) -> Void

    @State private var kind: Mark.Kind?
    @State private var search = ""
    @State private var renderer = PageRenderer()
    @Environment(\.dismiss) private var dismiss

    private var shown: [(file: SubjectFile, marks: [Mark])] {
        all.compactMap { one in
            let marks = one.marks.filter { mark in
                (kind == nil || mark.kind == kind) && (search.isEmpty || mark.title.localizedStandardContains(search))
            }
            return marks.isEmpty ? nil : (one.file, marks)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                MarkFilter(marks: all.flatMap(\.marks), kind: $kind)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                ForEach(shown, id: \.file.id) { one in
                    Section {
                        ForEach(one.marks) { mark in
                            Button {
                                onOpen(one.file, mark)
                                dismiss()
                            } label: {
                                MarkRow(mark: mark) { await picture(of: mark, in: one.file) }
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text(verbatim: one.file.name)
                    }
                    .groupedRows()
                }
            }
            .groupedPage()
            .overlay { if shown.isEmpty { ContentUnavailableView.search(text: search) } }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: L("Search highlights"))
            .navigationTitle(L("Highlights"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Done")) { dismiss() } } }
        }
        .accessibilityIdentifier("folder.marks")
    }

    private func picture(of mark: Mark, in file: SubjectFile) async -> UIImage? {
        let folder = files.writing(on: file, of: subject), index = folder.loadIndex()
        let size = CGSize(width: PaperLayout.pageWidth, height: max(mark.rect.maxY + 8, 1))
        let look = index.fullLook(of: mark.page, size: size, document: file.url, folder: folder.url)
        let area = mark.rect.insetBy(dx: -8, dy: -8).intersection(CGRect(origin: .zero, size: size))
        guard !area.isNull, area.width >= 1, area.height >= 1 else { return nil }
        return await renderer.image(of: look, region: area, pixels: min(area.width * 2, 1200), ink: folder.ink(index.key(of: mark.page)))
    }
}
