//
//  AskModel.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import Observation
import Theme
import UIKit

/// Questions about a piece of a page, and the answers to them.
@Observable @MainActor
final class AskModel: Identifiable {
    typealias Kind = AssistantQuestion.Kind

    struct Turn: Identifiable, Equatable {
        enum Source: Equatable {
            case action(Kind)
            case typedQuestion, writtenQuestion
            case prompt(id: String, isStarter: Bool)
        }

        let id = UUID()
        let question: String
        let answer: AnswerText
        /// As it came. The next question goes with it.
        let words: String
        let who: String
        let source: Source

        var cardQuestion: String? {
            switch source {
            case .action, .prompt(_, isStarter: true): nil
            case .typedQuestion, .writtenQuestion, .prompt(_, isStarter: false): question
            }
        }
    }

    /// Asks one after the other until somebody answers. Another one in tests.
    typealias Reply = @Sendable (AssistantQuestion, [AssistantKind]) async throws -> AssistantAnswer

    nonisolated static let questionsKey = "assistant.questions"

    private struct Pending {
        let kind: Kind
        let question: String
        let ink: UIImage?
        let source: Turn.Source
        let userInstructions: String
        let replyTo: UUID?
    }

    let piece: Piece
    let topic: String
    /// Around the loop on the screen. The window with the answers goes beside
    /// it.
    let loop: CGRect
    /// The piece as a picture. It is made for the first question.
    @ObservationIgnored private var picture: UIImage?
    private(set) var turns: [Turn] = []
    private(set) var selectedTurnID: UUID?
    private(set) var hasReplyTarget = false
    @ObservationIgnored private var selectionVersion = 0
    @ObservationIgnored private var versionAtSend = 0
    /// What is being answered right now.
    private(set) var waiting: String?
    private(set) var problem: String?
    /// What a service said, word for word.
    private(set) var details: String?
    /// The question is in a chat outside of the app, and its answer comes with
    /// the clipboard.
    private(set) var handed: (question: String, chat: ChatApp)?
    var words = ""
    var answersInArabic: Bool {
        didSet { defaults.set(answersInArabic, forKey: Self.arabicKey) }
    }
    private static let arabicKey = "assistant.answersInArabic"
    var side: CardMakerModel.AnswerKind
    private(set) var pen = PenText()
    package var prompts: [AskPromptLibrary.Prompt] { promptLibrary.prompts }
    /// Someone asked, and nobody can answer yet.
    var needsHelper = false {
        didSet { if !needsHelper { left = nil } }
    }
    /// The keyboard is up for a question.
    var isTyping = false

    @ObservationIgnored private let loadPicture: @MainActor () async -> UIImage?
    @ObservationIgnored let promptLibrary: AskPromptLibrary
    @ObservationIgnored private let reply: Reply
    @ObservationIgnored private let order: () -> [AssistantKind]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var last: Pending?
    /// Asked as soon as somebody can answer.
    @ObservationIgnored private var left: Pending?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(
        piece: Piece, topic: String, loop: CGRect = .zero, defaults: UserDefaults = .standard,
        promptLibrary: AskPromptLibrary = .shared,
        order: @escaping () -> [AssistantKind] = { AssistantKind.order() },
        reply: @escaping Reply = { try await AssistantDesk.answer($0, by: $1) }, picture: @escaping @MainActor () async -> UIImage?
    ) {
        self.piece = piece
        self.topic = topic
        self.loop = loop
        self.defaults = defaults
        self.promptLibrary = promptLibrary
        self.order = order
        self.reply = reply
        loadPicture = picture
        answersInArabic = defaults.object(forKey: Self.arabicKey) as? Bool ?? (Locale.preferredLanguages.first?.hasPrefix("ar") == true)
        side = CardMakerModel.lastKind
    }

    var isWorking: Bool { waiting != nil }
    /// Nothing was asked and nothing is written, so it can go without a word.
    var isUnused: Bool {
        turns.isEmpty && !isWorking && problem == nil && handed == nil && !needsHelper && pen.isEmpty && words.allSatisfy(\.isWhitespace)
    }
    var canAsk: Bool { !isWorking && (side == .written ? !pen.isEmpty : !words.allSatisfy(\.isWhitespace)) }
    var selectedTurn: Turn? { turns.first { $0.id == selectedTurnID } ?? turns.last }

    var selectedTurnLabel: String {
        guard let selectedTurn, let number = turns.firstIndex(where: { $0.id == selectedTurn.id }) else { return "" }
        return L("Reply \(number + 1): \(selectedTurn.question)")
    }

    func selectTurn(_ id: UUID) {
        guard turns.contains(where: { $0.id == id }) else { return }
        selectedTurnID = id
        hasReplyTarget = true
        selectionVersion += 1
    }

    func followLatest() {
        selectedTurnID = turns.last?.id
        hasReplyTarget = false
        selectionVersion += 1
    }

    func saveQuestionAsPrompt(_ turn: Turn) {
        if case .prompt(let id, _) = turn.source, let prompt = promptLibrary.prompt(id: id) {
            promptLibrary.saveQuestionAsPrompt(prompt.name, instructions: prompt.instructions)
        } else {
            promptLibrary.saveQuestionAsPrompt(turn.question)
        }
    }

    static func title(of kind: Kind) -> String {
        switch kind {
        case .explain: L("Explain")
        case .solve: L("Solve")
        case .own: L("Ask")
        }
    }

    // MARK: Asking

    /// Somebody can answer now, so the question goes to them.
    func goOn() {
        guard !order().isEmpty, let left else { return }
        needsHelper = false
        ask(left)
    }

    func ask(_ kind: Kind) {
        ask(Pending(kind: kind, question: Self.title(of: kind), ink: nil, source: .action(kind), userInstructions: "", replyTo: nil))
    }

    /// In my own words, typed or written.
    func ask() {
        guard canAsk else { return }
        if side == .written {
            // The one who answers reads the writing itself. The words only
            // stand above the answer.
            ask(Pending(
                kind: .own, question: pen.words().flatMap { $0.isEmpty ? nil : $0 } ?? L("My written question"),
                ink: pen.ink.pictureOnPaper(), source: .writtenQuestion, userInstructions: "", replyTo: selectedTurnID
            ))
        } else {
            ask(Pending(
                kind: .own, question: words.trimmingCharacters(in: .whitespacesAndNewlines), ink: nil,
                source: .typedQuestion, userInstructions: "", replyTo: selectedTurnID
            ))
        }
    }

    func ask(_ prompt: AskPromptLibrary.Prompt, replyingTo turnID: UUID?) {
        ask(Pending(
            kind: .own, question: prompt.name, ink: nil, source: .prompt(id: prompt.id, isStarter: prompt.isStarter),
            userInstructions: prompt.instructions, replyTo: turnID
        ))
    }

    private func ask(_ pending: Pending) {
        guard !isWorking else { return }
        guard !order().isEmpty else {
            left = pending
            needsHelper = true
            return
        }
        versionAtSend = selectionVersion
        last = pending
        waiting = pending.question
        problem = nil
        details = nil
        handed = nil
        work = Task { await answer(pending) }
    }

    func tryAgain() {
        guard let last else { return }
        ask(last)
    }

    func stop() {
        work?.cancel()
        work = nil
        waiting = nil
    }

    func tell(_ error: any Error) {
        problem = error.localizedDescription
        details = (error as? ServiceRefusal)?.details
    }

    /// For tests: until the answer is there.
    func finish() async { await work?.value }

    private func answer(_ pending: Pending) async {
        do {
            let asked = try await self.question(pending)
            let answer = try await reply(asked, order())
            try Task.checkCancellation()
            try add(answer, to: pending)
            waiting = nil
            if pending.source == .typedQuestion || pending.source == .writtenQuestion { clear() }
        } catch {
            // Whoever stopped it knows why there is no answer.
            guard !Task.isCancelled else { return }
            waiting = nil
            tell(error)
        }
    }

    private func add(_ answer: AssistantAnswer, to pending: Pending) throws {
        let text = AnswerText(answer.text)
        guard !text.isEmpty else { throw AssistantError.badAnswer }
        let turn = Turn(question: pending.question, answer: text, words: answer.text, who: answer.who, source: pending.source)
        turns.append(turn)
        if selectionVersion == versionAtSend { followLatest() }
    }

    private func question(_ pending: Pending) async throws -> AssistantQuestion {
        if picture == nil { picture = await loadPicture() }
        guard let picture = picture?.pngData() else { throw AskError.noPicture }
        var pictures = [picture], words = pending.question
        if let ink = pending.ink?.pngData() {
            pictures.append(ink)
            words = "The last picture is my question in my own handwriting. Answer it. The other picture is what it is about."
        }
        var earlier = turns.map { AssistantQuestion.Turn(question: $0.question, answer: $0.words) }
        if let replyTo = pending.replyTo, let index = turns.firstIndex(where: { $0.id == replyTo }) {
            let target = earlier.remove(at: index)
            earlier.append(target)
        }
        var request = AssistantQuestion(pending.kind, words: words, pictures: pictures, topic: topic, earlier: earlier)
        request.userInstructions = pending.userInstructions
        if answersInArabic { request.instructions = "Answer in Arabic. Keep equations and their variables as written." }
        return request
    }

    // MARK: In a chat outside of the app

    /// There is a question that can be asked there.
    var canHandOver: Bool { left != nil || last != nil }

    /// The question and the piece as one picture. `nil` when it could not be
    /// made.
    func handOver(to chat: ChatApp) async -> Data? {
        guard let open = left ?? last else { return nil }
        do {
            let asked = questionForChat(try await question(open), replyingTo: open.replyTo)
            versionAtSend = selectionVersion
            last = open
            needsHelper = false
            problem = nil
            details = nil
            handed = (open.question, chat)
            return ChatPicture.data(ChatApp.words(of: asked), pictures: asked.pictures.compactMap(UIImage.init))
        } catch {
            tell(error)
            return nil
        }
    }

    func questionForChat(_ question: AssistantQuestion, replyingTo turnID: UUID?) -> AssistantQuestion {
        var question = question
        if let turnID, let turn = turns.first(where: { $0.id == turnID }) {
            question.earlier = [AssistantQuestion.Turn(question: turn.question, answer: turn.words)]
        } else {
            question.earlier = []
        }
        return question
    }

    /// The answer that was copied there.
    func bring(_ text: String) {
        guard let handed else { return }
        do {
            guard let open = left ?? last else { return }
            try add(AssistantAnswer(text: text, who: handed.chat.name), to: open)
            self.handed = nil
            if open.source == .typedQuestion || open.source == .writtenQuestion { clear() }
        } catch {
            problem = L("There was no answer in what you copied. Copy it once more, and come back.")
        }
    }

    func stopWaitingForChat() { handed = nil }

    /// An answered question is not needed any more.
    private func clear() {
        words = ""
        pen = PenText()
    }

    // MARK: Showing

    enum Action: String, CaseIterable {
        case reply, page, card, copy

        var label: String {
            switch self {
            case .reply: L("Reply")
            case .page: L("Add to page")
            case .card: L("New Card…")
            case .copy: L("Copy")
            }
        }
    }

    /// The existing card renderer scrolls to the element named "answer".
    /// Only app-generated controls carry a turn ID. All answer text uses the safe renderer.
    var html: String {
        let buttons = Action.allCases.map { action in
            "<button type=\"button\" data-action=\"\(action.rawValue)\">\(AnswerText.escaped(action.label))</button>"
        }.joined()
        return turns.map { turn in
            let marker = turn.id == selectedTurnID ? " id=\"answer\"" : ""
            let question = turn.question.isEmpty ? "" : "<p class=\"question\" dir=\"auto\">\(AnswerText.escaped(turn.question))</p>"
            let note = L("\(turn.who) answered. It can be wrong, so check what matters.")
            return """
            <article data-turn="\(turn.id.uuidString)"\(marker)>
            \(question)\(turn.answer.html)
            <small dir="auto">\(AnswerText.escaped(note))</small>
            <footer>\(buttons)</footer>
            </article>
            """
        }.joined()
    }
}

enum AskError: LocalizedError {
    case noPicture

    var errorDescription: String? { L("The picture of this piece couldn't be made. Loop it once more.") }
}

extension TypedText {
    /// For a page, with a picture of every formula.
    @MainActor
    init(_ answer: AnswerText, pictures: FormulaPage, folder: WritingFolder) async throws {
        self.init()
        for line in answer.lines {
            var new = Line(style: line.start.style, depth: line.depth)
            for piece in line.pieces {
                switch piece {
                case .words(let words): new.parts.append(.init(text: words))
                case .formula(let tex): new.parts.append(.init(try await Formula(tex, pictures: pictures, folder: folder)))
                case .styled(let words, let bold, let italic, let code):
                    new.parts.append(.init(text: words, isBold: bold, isItalic: italic, isCode: code))
                case .link(let label, let destination):
                    new.parts.append(.init(text: label, link: AnswerText.safeLink(destination)))
                }
            }
            lines.append(new)
        }
    }
}

private extension AnswerText.Start {
    var style: TypedText.LineStyle {
        switch self {
        case .line, .formula: .text
        case .bullet: .bullet
        case .number: .number
        case .heading: .heading
        case .quote: .quote
        case .code: .code
        }
    }
}
