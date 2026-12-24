//
//  SubjectsView.swift
//  SubjectsFeature
//

package import AnkiKit
package import SwiftUI
import Theme
import UI

/// One folder for each subject: PDFs, handwritten notes and the deck.
package struct SubjectsView: View {
    private let files: SubjectFiles
    private let onStudy: (DeckID) -> Void

    @Environment(\.palette) private var palette
    @State private var subjects: [Subject] = []
    @State private var path: [Subject] = []
    @State private var isNaming = false
    @State private var renamed: Subject?
    @State private var name = ""
    @State private var deleted: Subject?
    @State private var error: String?

    package init(onStudy: @escaping (DeckID) -> Void) {
        files = SubjectFiles()
        self.onStudy = onStudy
    }

    package var body: some View {
        NavigationStack(path: $path) {
            list
                .navigationTitle(L("Subjects"))
                .navigationBarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button(L("New Subject"), systemImage: "plus") { startNaming(nil) }
                            .accessibilityIdentifier("subjects.new")
                    }
                }
                .navigationDestination(for: Subject.self) { subject in
                    SubjectView(subject: subject, files: files, onStudy: onStudy)
                }
        }
        .onAppear(perform: load)
        .alert(renamed == nil ? L("New Subject") : L("Rename Subject"), isPresented: $isNaming) {
            TextField(L("Name"), text: $name)
            Button(L("Cancel"), role: .cancel) {}
            Button(renamed == nil ? L("Create") : L("Rename"), action: saveName)
        }
        .confirmationDialog(
            L("Delete “\(deleted?.name ?? "")”?"), isPresented: Binding(
                get: { deleted != nil }, set: { if !$0 { deleted = nil } }
            ), titleVisibility: .visible, presenting: deleted
        ) { subject in
            Button(L("Delete"), role: .destructive) { delete(subject) }
        } message: { _ in
            Text("Its PDFs in Amgi, your notes and everything you wrote on them are deleted. This can't be undone. Your cards stay.", bundle: .module)
        }
        .subjectError($error)
    }

    private var list: some View {
        List {
            ForEach(subjects) { subject in
                NavigationLink(value: subject) {
                    SubjectRow(subject: subject, contents: files.contents(of: subject))
                }
                .contextMenu { actions(for: subject) }
                .swipeActions(edge: .trailing) { actions(for: subject) }
            }
            .groupedRows()
        }
        .groupedPage()
        .overlay {
            if subjects.isEmpty {
                ContentUnavailableView {
                    Label(L("No Subjects"), systemImage: "folder")
                } description: {
                    Text("A subject keeps your lecture PDFs, your notes and your deck in one place.", bundle: .module)
                } actions: {
                    Button(L("New Subject")) { startNaming(nil) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    @ViewBuilder
    private func actions(for subject: Subject) -> some View {
        Button(L("Delete…"), systemImage: "trash") { deleted = subject }
            .tint(palette.danger)
        Button(L("Rename…"), systemImage: "pencil") { startNaming(subject) }
    }

    private func load() {
        do {
            subjects = try files.subjects()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func startNaming(_ subject: Subject?) {
        renamed = subject
        name = subject?.name ?? ""
        isNaming = true
    }

    private func saveName() {
        do {
            if let renamed {
                _ = try files.rename(renamed, to: name)
            } else {
                path = [try files.create(name)]
            }
            load()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func delete(_ subject: Subject) {
        do {
            try files.delete(subject)
        } catch {
            self.error = error.localizedDescription
        }
        load()
    }
}

private struct SubjectRow: View {
    let subject: Subject
    let contents: SubjectContents

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            Image(systemName: "folder.fill")
                .foregroundStyle(palette.accent)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(subject.name)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                Text(verbatim: L("\(contents.documents.count) PDFs") + " · " + L("\(contents.notes.count) notes"))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .frame(minHeight: 44)
    }
}

extension View {
    func subjectError(_ message: Binding<String?>) -> some View {
        alert(L("That didn't work"), isPresented: Binding(
            get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
