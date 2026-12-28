//
//  AskSheet.swift
//  SubjectsFeature
//

import AppShared
import Handwriting
import SwiftUI
import Theme
import UI
import UIKit

/// The answer to a question about a piece of a page. More questions go below
/// it, and it can become a card or a part of the page.
struct AskSheet: View {
    enum Goal { case card(AnswerText, question: String), page(TypedText) }

    @Bindable var model: AskModel
    let document: DocumentModel
    let onDone: (Goal) -> Void

    @State private var formulas = FormulaPage()
    @State private var isPutting = false
    @State private var showsHelpers = false
    @State private var hasCopied = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            Group {
                if model.isSetUp { conversation } else { AssistantSettingsList(isInSheet: true) { Task { await model.start() } } }
            }
            .navigationTitle(model.isSetUp ? title : L("Who Should Answer?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .navigationDestination(isPresented: $showsHelpers) { AssistantSettingsList() }
        }
        .penBar(document.tools, isShown: model.isSetUp && !model.isWorking && model.side == .written && !showsHelpers)
        .task { await model.start() }
        .onDisappear { model.stop() }
        // A question that was written must not go with a stroke near the edge.
        .interactiveDismissDisabled(model.isWorking || model.canAsk || model.side == .written)
    }

    private var title: String { model.first.map(AskModel.title) ?? L("Ask About It") }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L("Close")) { dismiss() }.accessibilityIdentifier("ask.close")
        }
        if let last = model.turns.last {
            ToolbarItem(placement: .primaryAction) {
                Button(L("Make a Card")) {
                    dismiss()
                    onDone(.card(last.answer, question: last.question))
                }
                .accessibilityIdentifier("ask.card")
            }
            ToolbarItem(placement: .secondaryAction) {
                Button(L("Put on the Page"), systemImage: "text.append") { put(last.answer) }.disabled(isPutting)
            }
            ToolbarItem(placement: .secondaryAction) {
                Button(L("Copy"), systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = last.answer.forCard
                    hasCopied = true
                }
            }
            if model.canKeep(last.question) {
                ToolbarItem(placement: .secondaryAction) {
                    Button(L("Keep This Question"), systemImage: "bookmark") { model.keep(last.question) }
                }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button(L("Who Answers"), systemImage: "person.wave.2") { showsHelpers = true }
            }
        }
    }

    // MARK: Conversation

    private var conversation: some View {
        VStack(spacing: 0) {
            if model.turns.isEmpty { beginning } else { answers }
            Divider()
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                state
                if !model.isWorking {
                    suggestions
                    questionField
                }
            }
            .padding(AmgiSpacing.lg)
        }
        .background(palette.background)
        // Draws the formulas that go on the page.
        .background { FormulaWebView(page: formulas).frame(width: 600, height: 200).opacity(0.01).accessibilityHidden(true).allowsHitTesting(false) }
        .overlay(alignment: .bottom) {
            FeedbackToast(feedback: hasCopied ? L("Copied") : nil, onDismiss: { hasCopied = false }).padding(.bottom, AmgiSpacing.xxl)
        }
        .task(id: hasCopied) {
            guard hasCopied else { return }
            try? await Task.sleep(for: .seconds(2))
            hasCopied = false
        }
    }

    /// Before there is an answer: what was looped.
    private var beginning: some View {
        VStack {
            Spacer(minLength: 0)
            if let picture = model.picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: AmgiRadius.small))
                    .frame(maxWidth: 560, maxHeight: 320)
                    .accessibilityLabel(L("The piece you looped"))
            }
            Spacer(minLength: 0)
        }
        .padding(AmgiSpacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var answers: some View {
        AnswerFace(html: model.html)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("ask.answer")
    }

    @ViewBuilder
    private var state: some View {
        if let waiting = model.waiting {
            HStack(spacing: AmgiSpacing.md) {
                ProgressView()
                Text(waiting).lineLimit(1).foregroundStyle(palette.textSecondary)
                Spacer()
                Button(L("Stop")) { model.stop() }
            }
            .amgiFont(.body)
        } else if let problem = model.problem {
            HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.md) {
                Text(problem)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.danger)
                    .accessibilityIdentifier("ask.problem")
                Spacer()
                Button(L("Who Answers")) { showsHelpers = true }
                Button(L("Try Again")) { model.tryAgain() }.accessibilityIdentifier("ask.again")
            }
        } else if let last = model.turns.last {
            Text(L("\(last.who.who) answered. It can be wrong, so check what matters."))
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    // MARK: Questions

    /// My own ones first, then those that fit most answers.
    private var suggestions: some View {
        ScrollView(.horizontal) {
            HStack(spacing: AmgiSpacing.sm) {
                ForEach(model.kept, id: \.self) { question in
                    suggestion(question)
                        .contextMenu {
                            Button(L("Remove"), systemImage: "trash", role: .destructive) { model.forget(question) }
                        }
                }
                if model.turns.isEmpty {
                    ForEach([AskModel.Kind.explain, .solve], id: \.self) { kind in
                        Button(AskModel.title(of: kind)) { model.ask(kind, AskModel.title(of: kind)) }
                    }
                } else {
                    ForEach(AskModel.ready, id: \.self) { suggestion($0) }
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
        .scrollIndicators(.hidden)
    }

    private func suggestion(_ question: String) -> some View {
        Button(question) { model.ask(.own, question) }
    }

    @ViewBuilder
    private var questionField: some View {
        if model.side == .written {
            PaperCanvas(drawing: model.pen.ink, tools: document.tools, width: DerivationPanel.paperWidth) { model.pen.changed($0) }
                .onAppear { model.pen.tools = document.tools }
                // The paper reads its ink once.
                .id(ObjectIdentifier(model.pen))
                .frame(height: 130)
                .clipShape(.rect(cornerRadius: AmgiRadius.small))
                .overlay(alignment: .topLeading) {
                    if model.pen.isEmpty {
                        Text(L("Write your question here"))
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .padding(AmgiSpacing.md)
                            .allowsHitTesting(false)
                    }
                }
        } else {
            TextField(L("Your question"), text: $model.words, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("ask.words")
        }
        HStack {
            Button(model.side == .written ? L("Use the Keyboard") : L("Use the Pencil"), systemImage: model.side == .written ? "keyboard" : "pencil.tip") {
                model.side = model.side == .written ? .typed : .written
            }
            .accessibilityIdentifier("ask.side")
            Spacer()
            Button(L("Ask")) { model.ask() }
                .buttonStyle(.amgiProminent)
                .disabled(!model.canAsk)
                .accessibilityIdentifier("ask.send")
        }
    }

    private func put(_ answer: AnswerText) {
        isPutting = true
        Task {
            defer { isPutting = false }
            do {
                let text = try await TypedText(answer, pictures: formulas, folder: document.folder)
                dismiss()
                onDone(.page(text))
            } catch {
                model.tell(error)
            }
        }
    }
}

/// Answers with real formulas, drawn like the side of a card.
private struct AnswerFace: View {
    let html: String

    @Environment(\.cardPreview) private var cardPreview

    /// Of the page behind it, so that it does not look like a card.
    private static let look = """
        .card { font: 18px/1.5 -apple-system, sans-serif; text-align: left; max-width: 640px; margin: 0 auto; padding: 8px 12px; }
        .question { font-weight: 600; }
        p, li { margin: 0.5em 0; }
        hr { border: 0; border-top: 1px solid rgba(128, 128, 128, 0.4); margin: 1.2em 0; }
        """

    var body: some View { cardPreview?.card(html: html, css: Self.look, isAnswerSide: true, ordinal: 0) }
}
