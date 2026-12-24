//
//  DocumentView.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme
import UI

/// A PDF to read and write on, with the derivation of a formula beside it.
struct DocumentView: View {
    private struct Exported: Identifiable {
        let url: URL
        var id: URL { url }
    }

    let model: DocumentModel
    let onClose: () -> Void

    @State private var contents: DocumentContentsSheet.Tab?
    @State private var showsContents = false
    @State private var exported: Exported?
    @State private var isExporting = false
    @State private var exportError: String?

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            pages
                .background(palette.background)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.save() }
        }
        .onDisappear { model.save() }
        .sheet(isPresented: $showsContents) {
            DocumentContentsSheet(model: model, tab: contents ?? .pages)
        }
        .sheet(item: $exported) { ShareSheet(items: [$0.url]) }
        .alert(L("Couldn't save your writing"), isPresented: Binding(
            get: { model.saveError != nil }, set: { if !$0 { model.saveError = nil } }
        )) {
            Button(L("Try Again")) { model.save() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(model.saveError ?? "")
        }
        .alert(L("Couldn't make the PDF"), isPresented: Binding(
            get: { exportError != nil }, set: { if !$0 { exportError = nil } }
        )) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(exportError ?? "")
        }
    }

    // MARK: Pages and derivation

    @ViewBuilder
    private var pages: some View {
        if model.pageCount == 0 {
            ContentUnavailableView(L("This PDF can't be opened"), systemImage: "doc.questionmark")
        } else {
            GeometryReader { space in
                let isWide = space.size.width > space.size.height
                let layout = isWide
                    ? AnyLayout(HStackLayout(spacing: 0))
                    : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    DocumentPages(model: model, content: DocumentPages.Content(
                        layout: model.layout,
                        index: model.index,
                        openDerivation: model.openDerivation?.id,
                        isPicking: model.isPickingFormula,
                        target: model.target,
                        allowsFinger: model.tools.allowsFinger,
                        accent: palette.accent
                    ))
                    .overlay(alignment: .top) { if model.isPickingFormula { pickerHint } }
                    if let derivation = model.openDerivation {
                        Divider()
                        DerivationPanel(model: model, derivation: derivation)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }

    private var pickerHint: some View {
        HStack(spacing: AmgiSpacing.md) {
            Text("Circle the formula", bundle: .module)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
            Button(L("Cancel")) { model.isPickingFormula = false }
                .amgiFont(.body)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, AmgiSpacing.xl)
        .amgiMaterial(.regular, in: .capsule)
        .padding(.top, AmgiSpacing.md)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L("Close"), systemImage: "xmark") {
                model.save()
                onClose()
            }
            .labelStyle(.iconOnly)
        }
        ToolbarItem(placement: .principal) {
            Button { show(.pages) } label: {
                VStack(spacing: 0) {
                    Text(model.file.name)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Text("Page \(model.currentPage + 1) of \(model.pageCount)", bundle: .module)
                        .amgiFont(.micro, .monospacedDigits)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("Shows all pages"))
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button(L("Undo"), systemImage: "arrow.uturn.backward") { model.tools.undo() }
            Button(L("Pens"), systemImage: model.tools.showsPalette ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle") {
                model.tools.togglePalette()
            }
            Button(L("Add Derivation"), systemImage: "function") { model.isPickingFormula.toggle() }
                .accessibilityIdentifier("subjects.derivation.add")
            menu
        }
    }

    private var menu: some View {
        Menu {
            Section {
                Button(L("Pages and Search"), systemImage: "square.grid.2x2") { show(.pages) }
                    .keyboardShortcut("f", modifiers: .command)
                Button(L("Derivations"), systemImage: "function") { show(.derivations) }
            }
            Section {
                Button(L("Add Space Below Page"), systemImage: "rectangle.bottomhalf.inset.filled") {
                    model.addSpace(below: model.currentPage)
                }
                if model.canRemoveSpace(below: model.currentPage) {
                    Button(L("Remove Empty Space"), systemImage: "rectangle.compress.vertical") {
                        model.removeSpace(below: model.currentPage)
                    }
                }
                Button(L("Redo"), systemImage: "arrow.uturn.forward") { model.tools.redo() }
                Toggle(isOn: Binding(get: { model.tools.allowsFinger }, set: { model.tools.setAllowsFinger($0) })) {
                    Label(L("Draw with Finger"), systemImage: "hand.draw")
                }
            }
            Section {
                Button(L("Share as New PDF…"), systemImage: "square.and.arrow.up") { Task { await export() } }
                    .disabled(isExporting)
            }
        } label: {
            Label(L("More"), systemImage: "ellipsis")
        }
        .accessibilityIdentifier("subjects.document.menu")
    }

    private func show(_ tab: DocumentContentsSheet.Tab) {
        contents = tab
        showsContents = true
    }

    private func export() async {
        isExporting = true
        defer { isExporting = false }
        model.save()
        do {
            exported = Exported(url: try await model.export())
        } catch {
            exportError = error.localizedDescription
        }
    }
}
