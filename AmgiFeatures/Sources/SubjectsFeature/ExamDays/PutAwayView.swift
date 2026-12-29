//
//  PutAwayView.swift
//  SubjectsFeature
//

import AppShared
package import SwiftUI
import Theme
import UI

/// Subjects that are over. Their files are here, and no card comes.
package struct PutAwayView<Page: View>: View {
    private let store: FolderStore
    private let page: (Subject) -> Page

    @State private var opened: Subject?
    @Environment(\.palette) private var palette

    package init(store: FolderStore, @ViewBuilder page: @escaping (Subject) -> Page) {
        self.store = store
        self.page = page
    }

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
        .groupedPage(isLeading: true)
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
        .navigationDestination(item: $opened, destination: page)
        // It came back, or has another name now.
        .onChange(of: store.putAway) { _, now in
            if let opened, !now.contains(opened) { self.opened = nil }
        }
        .onAppear { store.load() }
    }

    /// Two buttons: a link would take the taps on "Bring Back" as well.
    private func row(_ subject: Subject) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            Button { opened = subject } label: {
                HStack(spacing: AmgiSpacing.md) {
                    FolderMark(tint: store.tint(of: subject)).frame(width: 30)
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text(subject.name).foregroundStyle(palette.textPrimary)
                        if let exam = store.settings(of: subject).examDate {
                            Text("Exam on \(exam.formatted(date: .long, time: .omitted))", bundle: .module)
                                .amgiFont(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("putAway.open")
            Button { Task { await store.bringBack(subject) } } label: { Text("Bring Back", bundle: .module) }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .accessibilityIdentifier("putAway.back")
            MoreMenu(for: subject.name) { FolderMenuItems(store: store, subject: subject) }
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
        RowGroup {
            HStack(spacing: AmgiSpacing.md) {
                Label(L("This folder is put away. No cards come from it."), systemImage: "archivebox")
                    .foregroundStyle(palette.textSecondary)
                Spacer(minLength: 0)
                Button(L("Bring Back")) { Task { await store.bringBack(subject) } }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
        }
    }
}
