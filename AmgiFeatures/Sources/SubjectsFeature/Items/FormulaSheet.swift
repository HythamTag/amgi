//
//  FormulaSheet.swift
//  SubjectsFeature
//

import AppShared
import BrowseFeature
import Foundation
import PencilKit
import SwiftUI
import Theme
import UI

/// Writes a formula where there is no paper for it, and shows at once how it
/// will look.
struct FormulaSheet: View {
    @MainActor
    struct Request: Identifiable {
        let id = UUID()
        /// The one to change, or nothing for a new one.
        let tex: String
        let writing: FormulaWriting
        let onDone: (_ tex: String, _ picture: FormulaPicture) -> Void

        /// - Parameter ink: the writing behind it, where that is known.
        init(tex: String = "", ink: PKDrawing? = nil, onDone: @escaping (_ tex: String, _ picture: FormulaPicture) -> Void) {
            self.tex = tex
            self.onDone = onDone
            writing = FormulaWriting(tex: tex, ink: ink)
        }
    }

    let request: Request

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var tex: String
    @State private var page = FormulaPage()
    @State private var isDrawing = false

    init(request: Request) {
        self.request = request
        _tex = State(initialValue: request.tex)
    }

    private var isEmpty: Bool { tex.allSatisfy(\.isWhitespace) }

    var body: some View {
        NavigationStack {
            VStack(spacing: AmgiSpacing.md) {
                FormulaWebView(page: page)
                    // The paper needs the room more.
                    .frame(maxWidth: .infinity, minHeight: 110, maxHeight: request.writing.way == .hand ? 180 : .infinity)
                    .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.control))
                    .overlay {
                        if isEmpty {
                            Text("Your formula shows up here.", bundle: .module)
                                .amgiFont(.body)
                                .foregroundStyle(Color(uiColor: PaperTint.white.color(of: .word)))
                        }
                    }
                    // On top of it, or the paper would jump below the pen.
                    .overlay(alignment: .bottomLeading) { if let problem = page.problem { FormulaProblem(problem).padding(AmgiSpacing.sm) } }
                    .accessibilityLabel(L("Formula: \(tex)"))
                FormulaField(tex: $tex, writing: request.writing, isTall: true)
            }
            .padding(AmgiSpacing.lg)
            .background(palette.background)
            .navigationTitle(request.tex.isEmpty ? L("New Formula") : L("Change Formula"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { Task { await finish() } }
                        .disabled(isEmpty || page.problem != nil || !page.isReady || isDrawing || request.writing.isWaiting)
                        .accessibilityIdentifier("formula.save")
                }
            }
        }
        .presentationSizing(.page)
        // A finger that moves the paper must not close it.
        .interactiveDismissDisabled()
        .task(id: tex) { await page.show(tex) }
    }

    private func finish() async {
        isDrawing = true
        defer { isDrawing = false }
        guard let drawn = await page.picture(of: tex) else { return }
        // First, because the box asks for the writing too.
        request.writing.keep(as: tex)
        request.onDone(tex, drawn)
        dismiss()
    }
}
