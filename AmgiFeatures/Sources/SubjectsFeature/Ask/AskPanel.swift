//
//  AskPanel.swift
//  SubjectsFeature
//

import AppShared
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
        let dock: Binding<VideoDock>
        let changeSize: (CGFloat) -> Void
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
        .onChange(of: model.turns.count) { asksAgain = false }
        .onDisappear { model.isTyping = false }
        .sheet(isPresented: Binding(get: { model.needsHelper || showsHelpers }, set: { if !$0 { closeHelpers() } })) { helpers }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            state
            if let selected = model.selectedTurn { replyActions(selected) }
            if !model.isWorking, model.handed == nil { questions }
        }
        .padding(AmgiSpacing.md)
    }

    // MARK: Header

    private static let headerHeight: CGFloat = 48

    private var header: some View {
        HStack(spacing: AmgiSpacing.xs) {
            VStack(alignment: .leading, spacing: 0) {
                Label(L("Ask About It"), systemImage: "sparkles")
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Text(L("Using selected area"))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("ask.context")
            .accessibilityAddTraits(.isHeader)
            .allowsHitTesting(false)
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
        .holdsWindow(isWriting: { [tools = document.tools] in tools.isWriting }, onHand: onHand)
        .sheet(isPresented: $showsPrompts) {
            NavigationStack {
                AskPromptsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(L("Done")) { showsPrompts = false }
                        }
                    }
            }
        }
        .background {
            if let onHand {
                palette.surface.overlay { WindowGrip(isWriting: { [tools = document.tools] in tools.isWriting }, onHand: onHand) }
                    .overlay(alignment: .top) {
                        // It says that this can be held.
                        Capsule().fill(palette.textTertiary).frame(width: 36, height: 4).padding(.top, AmgiSpacing.xs).allowsHitTesting(false)
                    }
            }
        }
    }

    private var more: some View {
        Menu {
            if let windowOptions {
                Section {
                    Picker(L("Place"), selection: windowOptions.dock) {
                        ForEach(VideoDock.allCases) { place in
                            Label(place.label, systemImage: place.symbol).tag(place)
                        }
                    }
                    .pickerStyle(.menu)
                    Button(L("Smaller"), systemImage: "minus.magnifyingglass") { windowOptions.changeSize(1 / 1.15) }
                    Button(L("Larger"), systemImage: "plus.magnifyingglass") { windowOptions.changeSize(1.15) }
                }
            }
            if let selected = model.selectedTurn {
                Section {
                    Button(L("Copy"), systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = selected.answer.forCard
                        hasCopied = true
                    }
                    if selected.cardQuestion != nil {
                        Button(L("Save as Prompt"), systemImage: "bookmark") {
                            model.saveQuestionAsPrompt(selected)
                        }
                    }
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
        } else if let last = model.turns.last {
            Text(L("\(last.who) answered. It can be wrong, so check what matters."))
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    @ViewBuilder
    private var questions: some View {
        if !model.turns.isEmpty {
            chips(Array(model.prompts.prefix(4)))
            if asksAgain { questionField } else { nextQuestion }
        } else {
            tiles
            if !model.prompts.isEmpty { chips(Array(model.prompts.prefix(4))) }
            questionField
        }
    }

    private func replyActions(_ selected: AskModel.Turn) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Menu {
                ForEach(Array(model.turns.enumerated()), id: \.element.id) { number, turn in
                    Button {
                        model.selectTurn(turn.id)
                    } label: {
                        let title = L("Reply \(number + 1): \(turn.question)")
                        if turn.id == selected.id { Label(title, systemImage: "checkmark") } else { Text(title) }
                    }
                }
            } label: {
                HStack {
                    Text(L("Actions for"))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text(model.selectedTurnLabel)
                        .lineLimit(1)
                        .foregroundStyle(palette.textPrimary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .accessibilityIdentifier("ask.reply")
            HStack(spacing: AmgiSpacing.sm) {
                result(L("New Card…"), "rectangle.stack.badge.plus") {
                    finish(.answer(selected.answer, model.piece, question: selected.cardQuestion), closes: onHand == nil)
                }
                .accessibilityIdentifier("ask.card")
                result(L("Put on the Page"), "text.append") { put(selected.answer) }
                    .disabled(isPutting)
                    .accessibilityIdentifier("ask.page")
            }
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

    private func result(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).lineLimit(1).frame(maxWidth: .infinity, minHeight: 32)
        }
        .amgiFont(.body)
        .buttonStyle(.bordered)
    }

    /// My own ones first, then those that fit most answers.
    private func chips(_ prompts: [AskPromptLibrary.Prompt]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: AmgiSpacing.sm) {
                ForEach(prompts) { prompt in
                    Button(prompt.name) { model.ask(prompt, replyingTo: model.selectedTurn?.id) }
                        .accessibilityIdentifier("ask.prompt.\(prompt.id)")
                }
                if model.prompts.count > 4 {
                    Button(L("More Prompts…")) { showsPrompts = true }
                        .accessibilityIdentifier("ask.prompts.more")
                }
                if prompts.isEmpty {
                    Button(L("Manage Prompts…")) { showsPrompts = true }
                        .accessibilityIdentifier("ask.prompts.manage")
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        }
        .scrollIndicators(.hidden)
    }

    private var nextQuestion: some View {
        Button { asksAgain = true } label: {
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
        HStack(alignment: .bottom, spacing: AmgiSpacing.sm) {
            if model.side == .written { paper } else { field }
            VStack(spacing: 0) {
                Button { model.side = model.side == .written ? .typed : .written } label: {
                    Image(systemName: model.side == .written ? "keyboard" : "pencil.tip").frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.accent)
                .accessibilityLabel(model.side == .written ? L("Use the Keyboard") : L("Use the Pencil"))
                .accessibilityIdentifier("ask.side")
                Button {
                    isTyping = false
                    model.ask()
                } label: {
                    Image(systemName: "arrow.up.circle.fill").imageScale(.large).amgiFont(.sectionHeading).frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(model.canAsk ? palette.accent : palette.textTertiary)
                .disabled(!model.canAsk)
                .accessibilityLabel(L("Ask"))
                .accessibilityIdentifier("ask.send")
            }
        }
    }

    private var field: some View {
        TextField(L("Ask anything…"), text: $model.words, axis: .vertical)
            .lineLimit(1...4)
            .focused($isTyping)
            .padding(AmgiSpacing.md)
            .frame(minHeight: 88, alignment: .topLeading)
            .overlay { RoundedRectangle(cornerRadius: AmgiRadius.small).strokeBorder(palette.border, lineWidth: 1) }
            .accessibilityIdentifier("ask.words")
    }

    private var paper: some View {
        PaperCanvas(drawing: model.pen.ink, tools: document.tools, width: Self.paperWidth) { model.pen.changed($0) }
            .onAppear { model.pen.tools = document.tools }
            // The paper reads its ink once.
            .id(ObjectIdentifier(model.pen))
            .frame(height: 104)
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
        isPutting = true
        Task {
            defer { isPutting = false }
            do {
                let text = try await TypedText(answer, pictures: formulas, folder: document.folder)
                onClose()
                document.put(text, below: model.piece)
            } catch {
                model.tell(error)
            }
        }
    }
}
