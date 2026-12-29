//
//  CardEditor.swift
//  BrowseFeature
//

import AnkiClients
import Dependencies
import PhotosUI
import SwiftUI
import Theme
import UI
import UniformTypeIdentifiers

/// The fields of a card as they look on the card, with the tools above and
/// the details beside them. On a narrow window the details are one tap away.
/// Adding and changing a card share it.
struct CardEditor<Details: View, Tools: View>: View {
    let page: CardEditorPage
    let isCloze: Bool
    @ViewBuilder let tools: Tools
    @ViewBuilder let details: Details

    @Environment(\.palette) private var palette
    @State private var isWide = false
    @State private var showsDetails = false
    @State private var pictureError: String?
    @Dependency(\.mediaClient) private var media

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                CardEditorBar(page: page, isCloze: isCloze, onPicture: insert) { tools }
                CardEditorWebView(page: page)
                    // The keyboard makes the page smaller, not the panel.
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .top) { WaitingFields(names: page.waiting) }
                if let formula = page.formula, let writing = page.writing {
                    FormulaPanel(page: page, formula: formula, writing: writing)
                        .id(ObjectIdentifier(writing))
                        .transition(.move(edge: .bottom))
                }
            }
            if isWide {
                Divider()
                details.frame(width: 300)
            }
        }
        .animation(AmgiMotion.standard, value: page.formula == nil)
        .background(palette.background)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { isWide = $0 }
        .toolbar {
            if !isWide {
                ToolbarItem(placement: .primaryAction) {
                    Button(L("Details"), systemImage: "info.circle") { showsDetails = true }
                }
            }
        }
        .sheet(isPresented: $showsDetails) {
            NavigationStack {
                details
                    .navigationTitle(L("Details"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { showsDetails = false } }
                    }
            }
            .presentationDetents([.medium, .large])
        }
        .onAppear { page.onPicture = insert }
        .alert(
            L("Couldn't Add the Picture"),
            isPresented: Binding(get: { pictureError != nil }, set: { if !$0 { pictureError = nil } }),
            presenting: pictureError
        ) { _ in
            Button(L("OK"), role: .cancel) {}
        } message: { Text($0) }
    }

    private func insert(_ data: Data) {
        let media = media
        Task {
            do {
                page.insertPicture(named: try await CardPicture.save(data, to: media))
            } catch {
                pictureError = error.localizedDescription
            }
        }
    }
}

/// The fields as they look before anybody writes in them. They stand where the
/// page puts them a moment later.
private struct WaitingFields: View {
    let names: [String]

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 12) {
            ForEach(names.indices, id: \.self) { number in
                Text(verbatim: names[number])
                    .amgiFont(.captionBold)
                    .foregroundStyle(palette.textSecondary)
                    .padding(EdgeInsets(top: 14, leading: 18, bottom: 0, trailing: 18))
                    .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                    .background(palette.surface, in: .rect(cornerRadius: AmgiRadius.control))
            }
        }
        .padding(16)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The tools for the field with the cursor.
struct CardEditorBar<Tools: View>: View {
    let page: CardEditorPage
    let isCloze: Bool
    let onPicture: (Data) -> Void
    @ViewBuilder let tools: Tools

    @Environment(\.palette) private var palette
    @State private var picksPhoto = false
    @State private var picksFile = false
    @State private var photo: PhotosPickerItem?

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: AmgiSpacing.xs) {
                    tool(L("Bold"), "bold", isOn: page.style.bold) { page.perform(.bold) }
                        .keyboardShortcut("b", modifiers: .command)
                    tool(L("Italic"), "italic", isOn: page.style.italic) { page.perform(.italic) }
                        .keyboardShortcut("i", modifiers: .command)
                    tool(L("Underline"), "underline", isOn: page.style.underline) { page.perform(.underline) }
                        .keyboardShortcut("u", modifiers: .command)
                    tool(L("List"), "list.bullet", isOn: page.style.list) { page.perform(.list) }
                    Divider().frame(height: 24)
                    Button(L("Formula"), systemImage: "function") { page.addFormula() }
                        .modifier(NamedTool())
                        .accessibilityIdentifier("editor.formula")
                    pictureMenu
                    if isCloze {
                        Button(L("Hide Text"), systemImage: "rectangle.dashed") { page.hideSelection() }
                            .modifier(NamedTool())
                    }
                    tools
                }
                .padding(.horizontal, AmgiSpacing.md)
            }
            .scrollIndicators(.hidden)
            tool(L("Undo"), "arrow.uturn.backward") { page.perform(.undo) }
                .disabled(!page.style.canUndo)
            tool(L("Redo"), "arrow.uturn.forward") { page.perform(.redo) }
                .disabled(!page.style.canRedo)
                .padding(.trailing, AmgiSpacing.md)
        }
        .padding(.vertical, AmgiSpacing.xs)
        .background(palette.surface)
        .overlay(alignment: .bottom) { Divider() }
        .photosPicker(isPresented: $picksPhoto, selection: $photo, matching: .images)
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [.image]) { result in
            guard let url = try? result.get() else { return }
            let isOpen = url.startAccessingSecurityScopedResource()
            defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) { onPicture(data) }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { onPicture(data) }
            }
        }
    }

    private var pictureMenu: some View {
        Menu {
            Button(L("From Photos"), systemImage: "photo.on.rectangle") { picksPhoto = true }
            Button(L("From Files"), systemImage: "folder") { picksFile = true }
        } label: {
            Label(L("Picture"), systemImage: "photo")
        }
        .modifier(NamedTool())
    }

    private func tool(_ title: String, _ symbol: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .amgiFont(.body)
            .foregroundStyle(isOn ? palette.accent : palette.textPrimary)
            .frame(width: 44, height: 44)
            .background(isOn ? palette.accentSoft : .clear, in: .rect(cornerRadius: AmgiRadius.small))
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A tool that shows its name, because its sign alone is not known to all.
private struct NamedTool: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .labelStyle(.titleAndIcon)
            .amgiFont(.body)
            .foregroundStyle(palette.accent)
            .padding(.horizontal, AmgiSpacing.sm)
            .frame(minHeight: 44)
            .buttonStyle(.plain)
    }
}
