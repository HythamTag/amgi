//
//  FormulaSheet.swift
//  SubjectsFeature
//

import AppShared
import BrowseFeature
import Foundation
import SwiftUI
import Theme
import UI

/// Types a formula for a page and shows it as it will look.
struct FormulaSheet: View {
    struct Request: Identifiable {
        let id = UUID()
        /// The one to change, or nothing for a new one.
        var tex = ""
        let onDone: (_ tex: String, _ picture: FormulaPicture) -> Void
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
            VStack(spacing: AmgiSpacing.lg) {
                FormulaWebView(page: page)
                    .frame(maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)
                    .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.control))
                    .overlay {
                        if isEmpty {
                            Text("Your formula shows up here.", bundle: .module)
                                .amgiFont(.body)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .accessibilityLabel(L("Formula: \(tex)"))
                if let problem = page.problem { FormulaProblem(problem) }
                FormulaField(tex: $tex)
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
                        .disabled(isEmpty || page.problem != nil || !page.isReady || isDrawing)
                        .accessibilityIdentifier("formula.save")
                }
            }
        }
        .interactiveDismissDisabled(tex != request.tex)
        .task(id: tex) { await page.show(tex) }
    }

    private func finish() async {
        isDrawing = true
        defer { isDrawing = false }
        guard let drawn = await page.picture(of: tex) else { return }
        request.onDone(tex, drawn)
        dismiss()
    }
}
