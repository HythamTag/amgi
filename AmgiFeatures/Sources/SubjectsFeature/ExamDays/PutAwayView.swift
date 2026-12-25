//
//  PutAwayView.swift
//  SubjectsFeature
//

package import SwiftUI
import Theme
import UI

/// Subjects that are over. Their files are here, and no card comes.
package struct PutAwayView: View {
    private let store: FolderStore

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    package init(store: FolderStore) { self.store = store }

    package var body: some View {
        List {
            if !store.putAway.isEmpty {
                Section {
                    ForEach(store.putAway) { row($0) }
                } footer: {
                    Text("Nothing was deleted. When you bring a folder back, its cards keep their dates, and those that waited come a few at a time.", bundle: .module)
                }
                .groupedRows()
            }
        }
        .groupedPage()
        .overlay {
            if store.putAway.isEmpty {
                ContentUnavailableView {
                    Label(L("Nothing Is Put Away"), systemImage: "archivebox")
                } description: {
                    Text("After an exam you can put its folder away. Then no cards come from it.", bundle: .module)
                }
            }
        }
        .navigationTitle(L("Put Away"))
        .onAppear { store.load() }
    }

    private func row(_ subject: Subject) -> some View {
        NavigationLink(value: subject) {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(store.settings(of: subject).tint.color(in: scheme))
                    .frame(width: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(subject.name).foregroundStyle(palette.textPrimary)
                    if let exam = store.settings(of: subject).examDate {
                        Text("Exam on \(exam.formatted(date: .long, time: .omitted))", bundle: .module)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                Button(L("Bring Back"), systemImage: "arrow.uturn.backward") { Task { await store.bringBack(subject) } }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .accessibilityIdentifier("putAway.back")
            }
            .frame(minHeight: 44)
        }
        .contextMenu { FolderMenuItems(store: store, subject: subject) }
    }
}

/// On top of a folder that was put away.
struct PutAwayRow: View {
    let store: FolderStore
    let subject: Subject

    @Environment(\.palette) private var palette

    var body: some View {
        Section {
            HStack(spacing: AmgiSpacing.md) {
                Label(L("This folder is put away. No cards come from it."), systemImage: "archivebox")
                    .foregroundStyle(palette.textSecondary)
                Spacer(minLength: 0)
                Button(L("Bring Back")) { Task { await store.bringBack(subject) } }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
        }
        .groupedRows()
    }
}
