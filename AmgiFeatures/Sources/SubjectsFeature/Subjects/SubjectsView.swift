//
//  SubjectsView.swift
//  SubjectsFeature
//

package import AnkiKit
package import SwiftUI
import Theme
import UI

/// The subjects in a list, with the selected one beside it. On iPhone the
/// subject opens on top of the list.
package struct SubjectsView: View {
    private let files: SubjectFiles
    private let onStudy: (DeckID) -> Void

    @State private var subjects: [Subject] = []
    @State private var selection: Subject?
    @State private var isNaming = false
    @State private var renamed: Subject?
    @State private var name = ""
    @State private var deleted: Subject?
    @State private var error: String?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase

    package init(onStudy: @escaping (DeckID) -> Void) {
        files = SubjectFiles()
        self.onStudy = onStudy
    }

    package var body: some View {
        NavigationSplitView {
            list
        } detail: {
            NavigationStack { page }
                .id(selection)
        }
        .navigationSplitViewStyle(.balanced)
        .onAppear(perform: load)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { load() }
        }
        .alert(renamed == nil ? L("New Subject") : L("Rename Subject"), isPresented: $isNaming) {
            TextField(L("Name"), text: $name)
            Button(L("Cancel"), role: .cancel) {}
            Button(renamed == nil ? L("Create") : L("Rename"), action: saveName)
        }
        .alert(
            L("Delete “\(deleted?.name ?? "")”?"),
            isPresented: Binding(get: { deleted != nil }, set: { if !$0 { deleted = nil } }),
            presenting: deleted
        ) { subject in
            Button(L("Delete"), role: .destructive) { delete(subject) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("Its PDFs in Amgi, your notes and everything you wrote on them are deleted. This can't be undone. Your cards stay.", bundle: .module)
        }
        .subjectError($error)
    }

    // MARK: List

    private var list: some View {
        List(selection: $selection) {
            ForEach(subjects) { subject in
                NavigationLink(value: subject) {
                    Label(subject.name, systemImage: "folder")
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(L("Delete"), systemImage: "trash", role: .destructive) { deleted = subject }
                    Button(L("Rename"), systemImage: "pencil") { startNaming(subject) }
                }
                .contextMenu {
                    Button(L("Rename…"), systemImage: "pencil") { startNaming(subject) }
                    Button(L("Delete…"), systemImage: "trash", role: .destructive) { deleted = subject }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle(L("Subjects"))
        .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 420)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("New Subject…"), systemImage: "plus") { startNaming(nil) }
                    .accessibilityIdentifier("subjects.new")
            }
        }
        .overlay {
            // Beside the list, the page says it.
            if subjects.isEmpty, sizeClass == .compact { noSubjects }
        }
    }

    // MARK: Page

    @ViewBuilder
    private var page: some View {
        if let selection {
            SubjectView(
                subject: selection, files: files, onStudy: onStudy,
                onRename: { startNaming(selection) }, onDelete: { deleted = selection }
            )
        } else {
            noSubjects
        }
    }

    private var noSubjects: some View {
        ContentUnavailableView {
            Label(L("No Subjects"), systemImage: "folder")
        } description: {
            Text("A subject keeps your lecture PDFs, your notes and your deck in one place.", bundle: .module)
        } actions: {
            Button(L("New Subject…")) { startNaming(nil) }
                .buttonStyle(.borderedProminent)
        }
    }

    // MARK: Actions

    private func load() {
        do {
            subjects = try files.subjects()
        } catch {
            self.error = error.localizedDescription
        }
        // The Files app can change the folders too.
        if let selected = selection, !subjects.contains(selected) { selection = nil }
        // Beside the list there is always a page.
        if sizeClass == .regular, selection == nil { selection = subjects.first }
    }

    private func startNaming(_ subject: Subject?) {
        renamed = subject
        name = subject?.name ?? ""
        isNaming = true
    }

    private func saveName() {
        do {
            let saved: Subject
            if let renamed {
                saved = try files.rename(renamed, to: name)
            } else {
                saved = try files.create(name)
            }
            load()
            selection = subjects.first { $0.id == saved.id }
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
