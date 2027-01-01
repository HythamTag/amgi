//
//  AskPanel.swift
//  SubjectsFeature
//

import AppShared
import Foundation
import Handwriting
import SwiftUI
import Theme
import UI
import UIKit
import UniformTypeIdentifiers

/// Questions about what was looped with the AI pen, and the answers. Nothing
/// is asked before a tap, and nothing else is in it.
struct AskPanel: View {
    struct WindowOptions {
        let controls: WindowControls
        let size: CGSize
        let fitQuestion: (CGFloat) -> Void
    }

    @Bindable var model: AskModel
    let document: DocumentModel
    /// `nil` in a sheet, which nobody moves.
    var onHand: ((WindowHand) -> Void)?
    var windowOptions: WindowOptions?
    let onClose: () -> Void

    @State private var formulas = FormulaPage()
    @State private var isPutting = false
    @State private var showsHelpers = false
    @State private var hasCopied = false
    @State private var showsPrompts = false
    @State private var picksPrompt = false
    @State private var pendingInsertion: AskModel.Turn?
    @State private var inserted: PageItem?
    @State private var insertionError: String?
    @Environment(\.dynamicTypeSize) private var textSize
    /// Below an answer there is one line for the next question. It opens on a
    /// tap.
    @State private var asksAgain = false
    /// The first answer waits for the page that draws its formulas.
    @State private var isShown = false
    @FocusState private var isTyping: Bool
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            header
            if !model.turns.isEmpty {
                AnswerFace(html: model.html, isConversation: true)
                    .environment(\.onCardShown) { isShown = true }
                    .environment(\.onPreviewAction) { id, action in perform(action, on: id) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay { if !isShown { ProgressView() } }
                    .accessibilityIdentifier("ask.answer")
                Divider()
            }
            if model.turns.isEmpty, let windowOptions {
                ScrollView {
                    controls.onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        windowOptions.fitQuestion($0 + Self.headerHeight)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                controls
                if model.turns.isEmpty { Spacer(minLength: 0) }
            }
        }
        .background(palette.surface)
        // Draws the formulas that go on the page.
        .background { FormulaWebView(page: formulas).frame(width: 600, height: 200).opacity(0.01).accessibilityHidden(true).allowsHitTesting(false) }
        .overlay(alignment: .bottom) {
            FeedbackToast(feedback: hasCopied ? L("Copied") : nil, onDismiss: { hasCopied = false }).padding(.bottom, AmgiSpacing.xl)
        }
        .task(id: hasCopied) {
            guard hasCopied else { return }
            try? await Task.sleep(for: .seconds(2))
            hasCopied = false
        }
        .onChange(of: isTyping) { model.isTyping = isTyping }
        .onChange(of: model.turns.count) {
            if model.words.isEmpty && model.pen.isEmpty && !model.hasReplyTarget { asksAgain = false }
        }
        .onDisappear { model.isTyping = false }
        .sheet(isPresented: Binding(get: { model.needsHelper || showsHelpers }, set: { if !$0 { closeHelpers() } })) { helpers }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            state
            if !model.isWorking, model.handed == nil {
                if model.hasReplyTarget {
                    HStack(spacing: AmgiSpacing.xs) {
                        Text(L("Replying to \(model.selectedTurnLabel)")).lineLimit(1)
                            .amgiFont(.caption).foregroundStyle(palette.textSecondary)
                        Spacer(minLength: 0)
                        PanelCloseButton(L("Reply to Latest")) { model.followLatest() }
                    }
                    .accessibilityIdentifier("ask.target")
                }
                questions
            }
        }
        .padding(.horizontal, AmgiSpacing.md)
        .padding(.vertical, AmgiSpacing.sm)
        .background(palette.surface)
        .confirmationDialog(L("Add to page \(pageName)?"), isPresented: Binding(
            get: { pendingInsertion != nil }, set: { if !$0 { pendingInsertion = nil } }
        ), titleVisibility: .visible, presenting: pendingInsertion) { turn in
            Button(L("Add to page \(pageName)")) { put(turn.answer) }
            Button(L("Cancel"), role: .cancel) {}
        }
    }

    private var pageName: String { document.index.name(of: model.piece.page) }

    // MARK: Header

    private static let headerHeight: CGFloat = 48

    private var header: some View {
        HStack(spacing: AmgiSpacing.xs) {
            VStack(alignment: .leading, spacing: 0) {
                if model.turns.isEmpty {
                    Label(L("Ask About It"), systemImage: "sparkles")
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                } else {
                    replyPicker
                }
                Text(L("Selected area · Page \(pageName)"))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .accessibilityIdentifier("ask.context")
            Spacer(minLength: AmgiSpacing.xs)
            Menu {
                Toggle(L("Answer in Arabic"), isOn: $model.answersInArabic)
            } label: {
                Image(systemName: "globe").frame(width: 44, height: 44).contentShape(.rect)
            }
            .foregroundStyle(palette.accent)
            .accessibilityLabel(L("Answer Language"))
            .accessibilityIdentifier("ask.language")
            more
            PanelCloseButton(L("Close"), action: onClose)
                .accessibilityIdentifier("ask.close")
        }
        .frame(height: Self.headerHeight)
        .padding(.leading, AmgiSpacing.md)
        .holdsWindow(isWriting: { [tools = document.tools] in tools.isWriting }, onHand: onHand, gripID: "ask.grip")
        .sheet(isPresented: $showsPrompts) {
            NavigationStack {
                AskPromptsView(library: model.promptLibrary)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(L("Done")) { showsPrompts = false }
                        }
                    }
            }
        }
    }

    private var more: some View {
        Menu {
            if let windowOptions {
                Section { windowOptions.controls }
            }
            if let selected = model.selectedTurn, selected.cardQuestion != nil {
                Button(L("Save as Prompt"), systemImage: "bookmark") {
                    model.saveQuestionAsPrompt(selected)
                }
            }
            Button(L("Manage Prompts"), systemImage: "slider.horizontal.3") { showsPrompts = true }
            Button(L("Who Answers"), systemImage: "person.wave.2") { showsHelpers = true }
        } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.accent)
        .accessibilityLabel(windowOptions == nil ? L("More") : L("Ask Panel Settings"))
        .accessibilityIdentifier("ask.more")
    }

    // MARK: Who answers

    private var helpers: some View {
        NavigationStack {
            AssistantSettingsList(isInSheet: model.needsHelper, onReady: model.goOn, onHandOver: model.canHandOver ? { chat in handOver(to: chat) } : nil)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Done"), action: closeHelpers).accessibilityIdentifier("ask.helpers.done")
                    }
                }
        }
    }

    /// Only the picture is copied, and it goes away by itself. The address of
    /// the chat has nothing of the question in it.
    private func handOver(to chat: ChatApp) {
        Task {
            guard let picture = await model.handOver(to: chat), let page = chat.page else { return closeHelpers() }
            UIPasteboard.general.setItems([[UTType.png.identifier: picture]], options: [.expirationDate: Date.now.addingTimeInterval(600)])
            closeHelpers()
            openURL(page)
        }
    }

    private func closeHelpers() {
        model.needsHelper = false
        showsHelpers = false
    }

    // MARK: Questions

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
            .frame(minHeight: 44)
        } else if let handed = model.handed {
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                Text(L("Paste your question in \(handed.chat.name). Then copy the answer there, and come back."))
                    .amgiFont(.body)
                    .fixedSize(horizontal: false, vertical: true)
                if let problem = model.problem { Text(problem).amgiFont(.caption).foregroundStyle(palette.danger) }
                HStack(spacing: AmgiSpacing.lg) {
                    PasteButton(payloadType: String.self) { texts in
                        Task { @MainActor in model.bring(texts.joined(separator: "\n")) }
                    }
                    Button(L("Cancel")) { model.stopWaitingForChat() }.accessibilityIdentifier("chat.cancel")
                }
                .frame(minHeight: 44)
            }
        } else if let problem = model.problem {
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Text(problem)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("ask.problem")
                if let details = model.details { RefusalDetails(details) }
                HStack(spacing: AmgiSpacing.lg) {
                    Button(L("Try Again")) { model.tryAgain() }.accessibilityIdentifier("ask.again")
                    Button(L("Who Answers")) { showsHelpers = true }.accessibilityIdentifier("ask.who")
                }
                .amgiFont(.body)
                .frame(minHeight: 44)
            }
        } else if let insertionError {
            HStack {
                Text(insertionError).amgiFont(.caption).foregroundStyle(palette.danger)
                Spacer(minLength: 0)
                PanelCloseButton(L("Dismiss")) { self.insertionError = nil }
            }
        } else if isPutting {
            ProgressView(L("Adding to page…"))
        } else if let inserted, document.item(inserted.id) == inserted {
            HStack(spacing: AmgiSpacing.sm) {
                Text(L("Added to page \(pageName)")).amgiFont(.caption)
                Spacer(minLength: 0)
                Button(L("Show")) { document.show(page: inserted.page, rect: inserted.rect) }
                    .accessibilityIdentifier("ask.show")
                Button(L("Undo")) {
                    if document.item(inserted.id) == inserted && !document.tools.isWriting {
                        document.delete(inserted)
                        self.inserted = nil
                    }
                }
                .accessibilityIdentifier("ask.undo")
                PanelCloseButton(L("Dismiss")) { self.inserted = nil }
            }
            .amgiFont(.body)
        }
    }

    private var compact: Bool {
        guard let size = windowOptions?.size else { return true }
        return size.width < 380 || size.height < 440 || textSize.isAccessibilitySize || isTyping
    }

    @ViewBuilder
    private var questions: some View {
        if model.turns.isEmpty { tiles }
        if !compact && !model.prompts.isEmpty { shortcuts }
        HStack(alignment: .bottom, spacing: AmgiSpacing.xs) {
            if compact || model.prompts.isEmpty { promptButton }
            if model.turns.isEmpty || asksAgain { questionField } else { nextQuestion }
        }
    }

    private var replyPicker: some View {
        Menu {
            ForEach(Array(model.turns.enumerated()), id: \.element.id) { number, turn in
                Button {
                    model.selectTurn(turn.id)
                } label: {
                    let title = L("Reply \(number + 1): \(turn.question)")
                    if turn.id == model.selectedTurnID { Label(title, systemImage: "checkmark") } else { Text(title) }
                }
            }
        } label: {
            HStack(spacing: AmgiSpacing.xs) {
                Text(model.selectedTurnLabel).lineLimit(1)
                Image(systemName: "chevron.down").amgiFont(.captionBold)
            }
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(palette.textPrimary)
        }
        .accessibilityLabel(model.selectedTurnLabel)
        .accessibilityIdentifier("ask.reply")
    }

    private func perform(_ name: String, on id: String) {
        guard let action = AskModel.Action(rawValue: name), let uuid = UUID(uuidString: id),
              let turn = model.turns.first(where: { $0.id == uuid }), !document.tools.isWriting else { return }
        switch action {
        case .reply:
            model.selectTurn(turn.id)
            asksAgain = true
        case .page:
            guard !isPutting else { return }
            if document.currentPage == model.piece.page { put(turn.answer) } else { pendingInsertion = turn }
        case .card:
            finish(.answer(turn.answer, model.piece, question: turn.cardQuestion), closes: windowOptions == nil)
        case .copy:
            UIPasteboard.general.string = turn.answer.forCard
            hasCopied = true
        }
    }

    private var tiles: some View {
        HStack(spacing: AmgiSpacing.sm) {
            ActionTile(L("Explain"), "lightbulb") { model.ask(.explain) }.accessibilityIdentifier("ask.explain")
            ActionTile(L("Solve"), "equal.square") { model.ask(.solve) }.accessibilityIdentifier("ask.solve")
            // Only my own handwriting can become type.
            if !document.writing(in: model.piece).isEmpty {
                ActionTile(L("Turn Into Type"), WritingSign.type) { finish(.typeOf(model.piece), closes: true) }.accessibilityIdentifier("ask.type")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func run(_ prompt: AskPromptLibrary.Prompt) {
        picksPrompt = false
        model.ask(prompt, replyingTo: model.selectedTurnID)
    }

    private var promptButton: some View {
        Button { picksPrompt = true } label: {
            Image(systemName: "text.bubble").frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel(L("All Prompts"))
        .accessibilityIdentifier("ask.prompts.more")
        .popover(isPresented: $picksPrompt) {
            NavigationStack {
                AskPromptsView(library: model.promptLibrary, run: run)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(L("Cancel")) { picksPrompt = false }
                        }
                    }
            }
            .frame(idealWidth: 360, idealHeight: 420)
        }
    }

    private var shortcuts: some View {
        HStack(spacing: AmgiSpacing.xs) {
            promptButton
            ScrollView(.horizontal) {
                HStack(spacing: AmgiSpacing.sm) {
                    ForEach(Array(model.prompts.prefix(3))) { prompt in
                        Button(prompt.name) { run(prompt) }
                            .accessibilityIdentifier("ask.prompt.\(prompt.id)")
                            .frame(minHeight: 44)
                    }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var nextQuestion: some View {
        Button { asksAgain = true; isTyping = model.side == .typed } label: {
            HStack {
                Text("Ask something else…", bundle: .module).foregroundStyle(palette.textSecondary)
                Spacer()
                Image(systemName: model.side == .written ? "pencil.tip" : "keyboard").foregroundStyle(palette.accent)
            }
            .amgiFont(.body)
            .padding(.horizontal, AmgiSpacing.md)
            .frame(minHeight: 44)
            .overlay { RoundedRectangle(cornerRadius: AmgiRadius.small).strokeBorder(palette.border, lineWidth: 1) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ask.next")
    }

    /// The pencil writes in it at once. The keyboard is one tap away.
    private var questionField: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if model.side == .written { paper } else { field }
            Button {
                model.side = model.side == .written ? .typed : .written
                isTyping = model.side == .typed
            } label: {
                Image(systemName: model.side == .written ? "keyboard" : "pencil.tip").frame(width: 44, height: 44).contentShape(.rect)
            }
            .foregroundStyle(palette.accent)
            .accessibilityLabel(model.side == .written ? L("Use the Keyboard") : L("Use the Pencil"))
            .accessibilityIdentifier("ask.side")
            Button {
                isTyping = false
                model.ask()
            } label: {
                Image(systemName: "arrow.up.circle.fill").imageScale(.large).amgiFont(.sectionHeading).frame(width: 44, height: 44).contentShape(.rect)
            }
            .foregroundStyle(model.canAsk ? palette.accent : palette.textTertiary)
            .accessibilityLabel(L("Ask"))
            .accessibilityIdentifier("ask.send")
            .disabled(!model.canAsk)
        }
        .buttonStyle(.plain)
    }

    private var field: some View {
        TextField(L("Ask anything…"), text: $model.words, axis: .vertical)
            .lineLimit(1...(compact ? 2 : 4))
            .focused($isTyping)
            .padding(AmgiSpacing.md)
            .frame(minHeight: 44, alignment: .leading)
            .overlay { RoundedRectangle(cornerRadius: AmgiRadius.small).strokeBorder(palette.border, lineWidth: 1) }
            .accessibilityIdentifier("ask.words")
    }

    private var paper: some View {
        PaperCanvas(drawing: model.pen.ink, tools: document.tools, width: Self.paperWidth) { model.pen.changed($0) }
            .onAppear { model.pen.tools = document.tools }
            // The paper reads its ink once.
            .id(ObjectIdentifier(model.pen))
            .frame(height: compact ? 76 : 104)
            .clipShape(.rect(cornerRadius: AmgiRadius.small))
            .overlay { RoundedRectangle(cornerRadius: AmgiRadius.small).strokeBorder(palette.border, lineWidth: 1) }
            .overlay(alignment: .topLeading) {
                if model.pen.isEmpty {
                    Text(L("Ask anything… Write it here."))
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .padding(AmgiSpacing.md)
                        .allowsHitTesting(false)
                }
            }
    }

    private static let paperWidth: CGFloat = 480

    // MARK: Done

    private func finish(_ wish: ItemWish, closes: Bool) {
        if closes { onClose() }
        document.wish = wish
    }

    private func put(_ answer: AnswerText) {
        guard !isPutting else { return }
        let failure = L("Couldn’t add the answer. Select the area again.")
        guard (0..<document.pageCount).contains(model.piece.page) else {
            insertionError = failure
            return
        }
        let key = document.key(of: model.piece.page)
        isPutting = true
        inserted = nil
        insertionError = nil
        Task {
            defer { isPutting = false }
            do {
                let text = try await TypedText(answer, pictures: formulas, folder: document.folder)
                guard document.asked === model else { return }
                guard document.pageCount > model.piece.page, document.key(of: model.piece.page) == key,
                      let item = document.put(text, below: model.piece) else {
                    insertionError = failure
                    return
                }
                inserted = item
            } catch {
                insertionError = error.localizedDescription
            }
        }
    }
}
