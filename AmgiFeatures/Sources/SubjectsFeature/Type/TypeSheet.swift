//
//  TypeSheet.swift
//  SubjectsFeature
//

import AppCore
import Handwriting
import OSLog
import SwiftUI
import Theme
import UI
import UIKit

/// My writing on one side, and what was read in it on the other. Every sign
/// can be tapped and changed.
struct TypeSheet: View {
    @Bindable var model: TypeMakerModel
    let folder: WritingFolder
    /// `keeps` leaves the handwriting where it is.
    let onDone: (_ text: TypedText, _ keeps: Bool) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage(ReaderSettings.Keys.marksUnsure) private var marksUnsure = true
    @State private var pictures = FormulaPage()
    @State private var formula: FormulaSheet.Request?
    @State private var wasCopied = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                sides
                if let question = model.question { cards(question) }
                status
                lettersRow
                buttons
            }
            .padding(AmgiSpacing.lg)
            .background(palette.background)
            // Draws the formulas for the page. Nobody has to see that.
            .background { FormulaWebView(page: pictures).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true) }
            .navigationTitle(L("Turn Into Type"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
            }
        }
        .presentationSizing(.page)
        .interactiveDismissDisabled(model.isMaking)
        .onAppear { model.startReading(trace: true) }
        .onDisappear { model.cancelReading() }
        .sheet(item: $formula) { FormulaSheet(request: $0) }
        .subjectError($model.error)
        .sensoryFeedback(.success, trigger: wasCopied) { _, new in new }
    }

    // MARK: Both sides

    private var sides: some View {
        let layout = sizeClass == .compact ? AnyLayout(VStackLayout(spacing: AmgiSpacing.md)) : AnyLayout(HStackLayout(spacing: AmgiSpacing.md))
        return layout {
            side(L("My Writing")) {
                if let picture = model.picture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(AmgiSpacing.md)
                        .accessibilityLabel(L("My Writing"))
                }
            }
            side(L("Typed")) {
                if model.lines.isEmpty {
                    if model.isReading { ProgressView(L("Reading…")) }
                    else {
                        ContentUnavailableView {
                            Label(L("Nothing Found"), systemImage: "text.magnifyingglass")
                        } description: {
                            Text(L("The reader could not convert this selection."))
                        } actions: {
                            if model.canReadAsFormula {
                                Button(L("Read as Formula")) { model.startReading(trace: true, asFormula: true) }
                            }
                        }
                    }
                } else {
                    TypedLinesView(lines: model.lines, open: model.touched, look: TypedLinesView.Look(
                        letters: model.letters, ink: Color(uiColor: PaperTint.white.color(of: model.colour)), mark: palette.warning, accent: palette.accent,
                        marksUnsure: marksUnsure
                    )) { model.touched = $0 }
                    .popover(item: $model.touched, attachmentAnchor: .rect(.rect(model.touched?.rect ?? .zero))) { touched in
                        SignPicker(model: model, touched: touched) { editFormula(line: touched.line) }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func side(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            Text(title)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
            ZStack { content() }
                .environment(\.colorScheme, .light)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Ink is made for paper.
                .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.control))
        }
    }

    // MARK: From my cards

    private func cards(_ question: TypeMakerModel.Question) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            HStack {
                Text("Is it one of these? They are from your cards.", bundle: .module)
                    .amgiFont(.captionBold)
                    .foregroundStyle(palette.textSecondary)
                Spacer(minLength: AmgiSpacing.md)
                Button(L("None of These")) { model.pickNone() }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("type.none")
            }
            KnownFormulaPicker(question.formulas) { model.pick($0) }
        }
    }

    // MARK: How it went

    @ViewBuilder
    private var status: some View {
        if let reading = model.reading {
            HStack(spacing: AmgiSpacing.sm) {
                if reading.isWaiting {
                    ProgressView()
                } else {
                    let needsReview = model.isEmpty || reading.problem != nil || model.hasUnreadLines
                    Image(systemName: needsReview ? "exclamationmark.triangle" : "checkmark")
                        .foregroundStyle(needsReview ? palette.warning : palette.positive)
                        .accessibilityHidden(true)
                }
                Text([source(of: reading), advice].compactMap(\.self).joined(separator: " "))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(minHeight: 24)
            .accessibilityElement(children: .combine)
            if model.canReadAsFormula, !model.lines.isEmpty {
                Button(L("Read Selection as One Formula")) { model.startReading(trace: true, asFormula: true) }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func source(of reading: Reading) -> String? {
        if reading.isWaiting {
            if let checking = reading.checking {
                return L("Checking uncertain formulas with \(checking.label)…")
            }
            return L("Reading uncertain formulas…")
        }
        if let problem = reading.problem { return problem }
        return switch reading.source {
        case .online(.computer): L("Read by the AI on your computer.")
        case .online(.gemini): L("Read by Gemini.")
        case .online: L("Read by the online reader.")
        case .onDevice: L("Read on this iPad.")
        case .words: nil
        }
    }

    private var advice: String? {
        if model.isEmpty { return nil }
        if model.hasUnreadLines { return L("Some lines could not be read. Tap an empty line to correct it, or use Keep Both to save what was read.") }
        let count = marksUnsure ? model.unsureCount : 0
        return count > 0 ? L("\(count) signs are marked. Tap a sign to change it.") : L("Tap anything that is wrong.")
    }

    // MARK: Letters

    private var lettersRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: AmgiSpacing.sm) {
                ForEach(Letters.allCases) { letters in
                    Button { model.letters = letters } label: {
                        Text(letters.label)
                            .font(letters.label(size: 18))
                            .foregroundStyle(model.letters == letters ? palette.accent : palette.textPrimary)
                            .padding(.horizontal, AmgiSpacing.lg)
                            .frame(minHeight: 44)
                            .background(palette.surfaceElevated, in: .capsule)
                            .overlay { if model.letters == letters { Capsule().strokeBorder(palette.accent, lineWidth: 2) } }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.letters == letters ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityLabel(L("Font"))
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: AmgiSpacing.md) {
            Menu {
                Button(L("Copy as Text")) { copy { tex in "$\(tex)$" } }
                Button(L("Copy as LaTeX")) { copy { tex in "\\[\(tex)\\]" } }
            } label: {
                Label(wasCopied ? L("Copied") : L("Copy"), systemImage: wasCopied ? "checkmark" : "doc.on.doc")
                    .frame(minHeight: 44)
            }
            .disabled(model.isEmpty)
            Spacer()
            Button(L("Keep Both")) { finish(keeps: true) }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("type.keep")
            Button(L("Replace My Writing")) { finish(keeps: false) }
                .buttonStyle(.amgiProminent)
                .accessibilityIdentifier("type.replace")
                .disabled(!model.canReplaceWriting)
        }
        .controlSize(.large)
        .disabled(model.isMaking || model.isReading || model.isEmpty)
    }

    private func copy(_ formula: (String) -> String) {
        UIPasteboard.general.string = model.plain(formula)
        wasCopied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            wasCopied = false
        }
    }

    private func editFormula(line: Int) {
        let tex = model.lines[line].signs.tex
        model.touched = nil
        Task {
            // The popover has to be gone first.
            try? await Task.sleep(for: .milliseconds(400))
            formula = FormulaSheet.Request(tex: tex, ink: model.ink(line: line)) { tex, _ in model.setTeX(tex, line: line) }
        }
    }

    private func finish(keeps: Bool) {
        guard !model.isMaking, !model.isReading, !model.isEmpty, keeps || model.canReplaceWriting else { return }
        Task {
            var stage = "formula rendering"
            do {
                let text = try await model.text(pictures: pictures, folder: folder)
                Log.reader.notice("Turn Into Type prepared \(text.lines.count, privacy: .public) typed lines")
                stage = "placement"
                try onDone(text, keeps)
                model.learn()
                dismiss()
            } catch {
                let fault = error as NSError
                Log.reader.error("Turn Into Type \(stage, privacy: .public) failed: \(fault.domain, privacy: .public) \(fault.code, privacy: .public)")
                model.error = error.localizedDescription
            }
        }
    }
}
