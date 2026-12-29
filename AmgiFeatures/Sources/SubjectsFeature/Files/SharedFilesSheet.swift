//
//  SharedFilesSheet.swift
//  SubjectsFeature
//

import AppShared
package import SwiftUI
import Theme
import UI
import UIKit
import UniformTypeIdentifiers

/// Asks for the folder of what another app gave. One tap, and it is there.
struct SharedFilesSheet: View {
    let shared: SharedFiles
    let store: FolderStore
    /// The sheet closes by itself.
    let onAdded: (Subject, Added) -> Void

    @Environment(\.palette) private var palette
    @State private var picture: UIImage?
    @State private var asksForName = false
    @State private var newName = ""
    @State private var error: String?

    private var title: String {
        shared.waiting.count == 1 ? shared.waiting[0].deletingPathExtension().lastPathComponent : L("\(shared.waiting.count) PDFs")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AmgiSpacing.xl) {
                    preview
                    RowGroup {
                        ForEach(store.active) { subject in
                            Button { put(into: subject) } label: { row(subject.name) { FolderMark(tint: store.tint(of: subject)) } }
                                .accessibilityIdentifier("shared.in.\(subject.name)")
                        }
                        Button {
                            newName = ""
                            asksForName = true
                        } label: {
                            row(L("New Folder…")) { Image(systemName: "folder.badge.plus").foregroundStyle(palette.accent) }
                        }
                        .accessibilityIdentifier("shared.newFolder")
                    }
                    .buttonStyle(.plain)
                }
                .padding(AmgiSpacing.xl)
                .frame(maxWidth: .infinity)
            }
            .background(palette.background)
            .navigationTitle(L("In Which Folder?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { shared.drop() }
                        .accessibilityIdentifier("shared.cancel")
                }
            }
        }
        .alert(L("New Folder"), isPresented: $asksForName) {
            TextField(L("Name"), text: $newName)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Create"), action: create)
        }
        .subjectError($error)
        .task(id: shared.waiting.first) {
            guard let first = shared.waiting.first else { return }
            picture = await PageRenderer(isForTile: true).firstPage(of: first, pixels: 500)
        }
    }

    private var preview: some View {
        VStack(spacing: AmgiSpacing.md) {
            if let picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 260, maxHeight: 170)
                    .clipShape(.rect(cornerRadius: AmgiRadius.small))
                    .amgiChromeShadow(RoundedRectangle(cornerRadius: AmgiRadius.small), radius: 8, y: 4, opacity: 0.18)
                    .accessibilityHidden(true)
            }
            Text(title)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
        }
    }

    private func row(_ name: String, @ViewBuilder symbol: () -> some View) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            symbol().frame(width: 28)
            Text(name)
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private func create() {
        do {
            let subject = try store.files.create(newName)
            store.load()
            put(into: subject)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func put(into subject: Subject) {
        do {
            onAdded(subject, try shared.put(into: subject, of: store.files))
        } catch {
            // What another app gave can be no PDF at all.
            shared.error = error.localizedDescription
        }
    }
}

extension View {
    /// Asks for the folder when another app shares a PDF. A document that
    /// covers the folders asks itself.
    package func sharedFiles(store: FolderStore, onOpen: @escaping (Subject) -> Void) -> some View {
        modifier(SharedFilesQuestion(store: store, onOpen: onOpen))
    }

    /// The same over an open document.
    func sharedFiles(onAdded: @escaping (Subject, Added) -> Void) -> some View {
        modifier(SharedFilesCover(onAdded: onAdded))
    }

    /// Takes PDFs that are dragged here from another app.
    func takesPDFs(_ label: String, onDrop: @escaping ([URL]) -> Void) -> some View {
        modifier(DraggedFiles(label: label, onDrop: onDrop))
    }
}

private struct SharedFilesQuestion: ViewModifier {
    let store: FolderStore
    let onOpen: (Subject) -> Void

    private let shared = SharedFiles.shared
    /// It opens when the sheet is gone: only one thing can cover the screen.
    @State private var made: (subject: Subject, added: Added)?

    init(store: FolderStore, onOpen: @escaping (Subject) -> Void) {
        self.store = store
        self.onOpen = onOpen
    }

    func body(content: Content) -> some View {
        let isInFront = shared.documents == 0, asks = isInFront && !shared.waiting.isEmpty, error = isInFront ? shared.error : nil
        content
            .onAppear { shared.store = store }
            .sheet(isPresented: Binding(get: { asks }, set: { if !$0, isInFront { shared.drop() } }), onDismiss: show) {
                SharedFilesSheet(shared: shared, store: store) { made = ($0, $1) }
            }
            .subjectError(Binding(get: { error }, set: { shared.error = $0 }))
    }

    private func show() {
        guard let made else { return }
        self.made = nil
        store.load()
        store.wish = .init(folder: made.subject.id, kind: .added(made.added))
        onOpen(made.subject)
    }
}

private struct SharedFilesCover: ViewModifier {
    let onAdded: (Subject, Added) -> Void

    private let shared = SharedFiles.shared
    @State private var made: (subject: Subject, added: Added)?

    init(onAdded: @escaping (Subject, Added) -> Void) { self.onAdded = onAdded }

    func body(content: Content) -> some View {
        let asks = shared.store != nil && !shared.waiting.isEmpty, error = shared.error
        content
            .onAppear { shared.documents += 1 }
            .onDisappear { shared.documents -= 1 }
            .sheet(isPresented: Binding(get: { asks }, set: { if !$0 { shared.drop() } }), onDismiss: show) {
                if let store = shared.store {
                    SharedFilesSheet(shared: shared, store: store) { made = ($0, $1) }
                }
            }
            .subjectError(Binding(get: { error }, set: { shared.error = $0 }))
    }

    private func show() {
        guard let made else { return }
        self.made = nil
        onAdded(made.subject, made.added)
    }
}

private struct DraggedFiles: ViewModifier {
    let label: String
    let onDrop: ([URL]) -> Void

    @Environment(\.palette) private var palette
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .onDrop(of: [.pdf], isTargeted: $isTargeted) { providers in
                Task {
                    let files = await SharedFiles.fetch(providers)
                    if !files.isEmpty { onDrop(files) }
                }
                return true
            }
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: AmgiRadius.card)
                        .strokeBorder(palette.accent, lineWidth: 3)
                        .overlay(alignment: .top) {
                            Text(label)
                                .amgiFont(.bodyEmphasis)
                                .foregroundStyle(palette.textPrimary)
                                .padding(.horizontal, AmgiSpacing.lg)
                                .padding(.vertical, AmgiSpacing.sm)
                                .background(palette.surfaceElevated, in: .capsule)
                                .padding(.top, AmgiSpacing.lg)
                        }
                        .padding(AmgiSpacing.xs)
                        .allowsHitTesting(false)
                }
            }
            .animation(AmgiMotion.standard, value: isTargeted)
    }
}
