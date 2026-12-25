//
//  FolderQuestions.swift
//  SubjectsFeature
//

import AppShared
package import SwiftUI
import Theme
import UI

extension View {
    /// The alerts and sheets that change a folder. Once, above all screens
    /// that show folders.
    ///
    /// - Parameter onSaved: a new or renamed folder; `old` is its former id.
    package func folderQuestions(
        _ store: FolderStore, onSaved: @escaping (_ folder: Subject, _ old: Subject.ID?) -> Void
    ) -> some View {
        modifier(FolderQuestions(store: store, onSaved: onSaved))
    }
}

private struct FolderQuestions: ViewModifier {
    @Bindable var store: FolderStore
    let onSaved: (Subject, Subject.ID?) -> Void

    func body(content: Content) -> some View {
        content
            .alert(
                store.naming == .new ? L("New Folder") : L("Rename Folder"),
                isPresented: Binding(get: { store.naming != nil }, set: { if !$0 { store.naming = nil } }),
                presenting: store.naming
            ) { naming in
                TextField(L("Name"), text: $store.nameField)
                Button(L("Cancel"), role: .cancel) {}
                Button(naming == .new ? L("Create") : L("Rename")) { save(naming) }
            }
            .alert(
                L("Delete “\(store.deleting?.name ?? "")”?"),
                isPresented: Binding(get: { store.deleting != nil }, set: { if !$0 { store.deleting = nil } }),
                presenting: store.deleting
            ) { subject in
                Button(L("Delete"), role: .destructive) { store.delete(subject) }
                Button(L("Cancel"), role: .cancel) {}
            } message: { _ in
                Text("It goes to the Trash with its files and everything you wrote on them. You can put it back for 30 days. Your cards stay.", bundle: .module)
            }
            .sheet(item: $store.datingExam) { ExamDateSheet(store: store, subject: $0) }
            .subjectError($store.error)
            .overlay(alignment: .bottom) {
                FeedbackToast(
                    feedback: store.note?.text,
                    onUndo: store.note?.undo.map { undo in { store.note = nil; undo() } },
                    onDismiss: { store.note = nil }
                )
                .animation(AmgiMotion.standard, value: store.note)
            }
            .task(id: store.note) {
                guard store.note != nil else { return }
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { store.note = nil }
            }
    }

    private func save(_ naming: FolderStore.Naming) {
        guard let saved = store.saveName(naming) else { return }
        if case .rename(let old) = naming { onSaved(saved, old.id) } else { onSaved(saved, nil) }
    }
}

/// Everything that can be done with a folder, the same in every menu.
package struct FolderMenuItems: View {
    private let store: FolderStore
    private let subject: Subject

    package init(store: FolderStore, subject: Subject) {
        self.store = store
        self.subject = subject
    }

    package var body: some View {
        Section {
            Button(L("Rename…"), systemImage: "pencil") { store.startRenaming(subject) }
            Picker(selection: Binding(
                get: { store.settings(of: subject).tint },
                set: { tint in store.change(subject) { $0.colorName = tint.rawValue } }
            )) {
                ForEach(FolderTint.allCases) { Text($0.label).tag($0) }
            } label: {
                Label(L("Colour"), systemImage: "paintpalette")
            }
            .pickerStyle(.menu)
            Button(L("Exam Date…"), systemImage: "calendar") { store.datingExam = subject }
        }
        Section {
            if store.settings(of: subject).putAway == nil {
                Button(L("Put Away"), systemImage: "archivebox") { Task { await store.putAway(subject) } }
                    .accessibilityIdentifier("folder.putAway")
            } else {
                Button(L("Bring Back"), systemImage: "arrow.uturn.backward") { Task { await store.bringBack(subject) } }
            }
        }
        Section {
            Button(L("Delete…"), systemImage: "trash", role: .destructive) { store.deleting = subject }
        }
    }
}

extension FolderTint {
    var label: String {
        switch self {
        case .blue: L("Blue")
        case .purple: L("Purple")
        case .pink: L("Pink")
        case .red: L("Red")
        case .orange: L("Orange")
        case .green: L("Green")
        case .teal: L("Teal")
        case .gray: L("Grey")
        }
    }
}

struct ExamDateSheet: View {
    let store: FolderStore
    let subject: Subject

    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                DatePicker(L("Exam"), selection: $date)
                    .datePickerStyle(.graphical)
                    .groupedRows()
                if store.settings(of: subject).examDate != nil {
                    Button(L("Remove Exam Date"), role: .destructive) {
                        store.change(subject) { $0.examDate = nil }
                        dismiss()
                    }
                    .groupedRows()
                }
            }
            .groupedPage()
            .navigationTitle(subject.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) {
                        store.change(subject) { $0.examDate = date }
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            // An exam does not start at 15:43.
            date = store.settings(of: subject).examDate ?? Calendar.current.dateInterval(of: .hour, for: .now)?.start ?? .now
        }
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
