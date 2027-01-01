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
        let id = UUID()
        let question: String
        let answer: AnswerText
        /// As it came. The next question goes with it.
        let words: String
        let who: String
    }

    /// Asks one after the other until somebody answers. Another one in tests.
    typealias Reply = @Sendable (AssistantQuestion, [AssistantKind]) async throws -> AssistantAnswer

    nonisolated static let questionsKey = "assistant.questions"

    let piece: Piece
    let topic: String
    /// Around the loop on the screen. The window with the answers goes beside
    /// it.
    let loop: CGRect
    /// The piece as a picture. It is made for the first question.
    @ObservationIgnored private var picture: UIImage?
    private(set) var turns: [Turn] = []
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
    /// My own questions, to ask them again with one tap.
    private(set) var kept: [String]
    /// Someone asked, and nobody can answer yet.
    var needsHelper = false {
        didSet { if !needsHelper { left = nil } }
    }
    /// The keyboard is up for a question.
    var isTyping = false

    @ObservationIgnored private let loadPicture: @MainActor () async -> UIImage?
    @ObservationIgnored private let reply: Reply
    @ObservationIgnored private let order: () -> [AssistantKind]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var last: (kind: Kind, question: String, ink: UIImage?)?
    /// Asked as soon as somebody can answer.
    @ObservationIgnored private var left: (kind: Kind, question: String, ink: UIImage?)?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(
        piece: Piece, topic: String, loop: CGRect = .zero, defaults: UserDefaults = .standard,
        order: @escaping () -> [AssistantKind] = { AssistantKind.order() },
        reply: @escaping Reply = { try await AssistantDesk.answer($0, by: $1) }, picture: @escaping @MainActor () async -> UIImage?
    ) {
        self.piece = piece
        self.topic = topic
        self.loop = loop
        self.defaults = defaults
        self.order = order
        self.reply = reply
        loadPicture = picture
        answersInArabic = defaults.object(forKey: Self.arabicKey) as? Bool ?? (Locale.preferredLanguages.first?.hasPrefix("ar") == true)
        side = CardMakerModel.lastKind
        kept = defaults.stringArray(forKey: Self.questionsKey) ?? []
    }

    var isWorking: Bool { waiting != nil }
    /// Nothing was asked and nothing is written, so it can go without a word.
    var isUnused: Bool {
        turns.isEmpty && !isWorking && problem == nil && handed == nil && !needsHelper && pen.isEmpty && words.allSatisfy(\.isWhitespace)
    }
    var canAsk: Bool { !isWorking && (side == .written ? !pen.isEmpty : !words.allSatisfy(\.isWhitespace)) }

    static func title(of kind: Kind) -> String {
        switch kind {
        case .explain: L("Explain")
        case .solve: L("Solve")
        case .own: L("Ask")
        }
    }

    /// Small questions that come up after most answers.
    static var ready: [String] { [L("Explain it more simply"), L("Give me an example"), L("Why is that true?"), L("Ask me a question about it")] }

    // MARK: Asking

    /// Somebody can answer now, so the question goes to them.
    func goOn() {
        guard !order().isEmpty, let left else { return }
        needsHelper = false
        ask(left.kind, left.question, ink: left.ink)
    }

    func ask(_ kind: Kind) { ask(kind, Self.title(of: kind)) }

    /// In my own words, typed or written.
    func ask() {
        guard canAsk else { return }
        if side == .written {
            // The one who answers reads the writing itself. The words only
            // stand above the answer.
            ask(.own, pen.words().flatMap { $0.isEmpty ? nil : $0 } ?? L("My written question"), ink: pen.ink.pictureOnPaper())
        } else {
            ask(.own, words.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    func ask(_ kind: Kind, _ question: String, ink: UIImage? = nil) {
        guard !isWorking else { return }
        guard !order().isEmpty else {
            left = (kind, question, ink)
            needsHelper = true
            return
        }
        last = (kind, question, ink)
        waiting = question
        problem = nil
        details = nil
        handed = nil
        work = Task { await answer(kind, question, ink: ink) }
    }

    func tryAgain() {
        guard let last else { return }
        ask(last.kind, last.question, ink: last.ink)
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

    private func answer(_ kind: Kind, _ question: String, ink: UIImage?) async {
        do {
            let asked = try await self.question(kind, question, ink: ink)
            let answer = try await reply(asked, order())
            try Task.checkCancellation()
            try add(answer, to: question)
            waiting = nil
            if kind == .own { clear() }
        } catch {
            // Whoever stopped it knows why there is no answer.
            guard !Task.isCancelled else { return }
            waiting = nil
            tell(error)
        }
    }

    private func add(_ answer: AssistantAnswer, to question: String) throws {
        let text = AnswerText(answer.text)
        guard !text.isEmpty else { throw AssistantError.badAnswer }
        turns.append(Turn(question: question, answer: text, words: answer.text, who: answer.who))
    }

    private func question(_ kind: Kind, _ question: String, ink: UIImage?) async throws -> AssistantQuestion {
        if picture == nil { picture = await loadPicture() }
        guard let picture = picture?.pngData() else { throw AskError.noPicture }
        var pictures = [picture], words = question
        if let ink = ink?.pngData() {
            pictures.append(ink)
            words = "The last picture is my question in my own handwriting. Answer it. The other picture is what it is about."
        }
        let earlier = turns.map { AssistantQuestion.Turn(question: $0.question, answer: $0.words) }
        var request = AssistantQuestion(kind, words: words, pictures: pictures, topic: topic, earlier: earlier)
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
            var asked = try await question(open.kind, open.question, ink: open.ink)
            // The chat remembers what was asked before.
            asked.earlier = []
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

    /// The answer that was copied there.
    func bring(_ text: String) {
        guard let handed else { return }
        do {
            try add(AssistantAnswer(text: text, who: handed.chat.name), to: handed.question)
            self.handed = nil
            if last?.kind == .own { clear() }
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

    // MARK: My questions

    /// In my own words, and I can see which ones.
    func isOwn(_ question: String) -> Bool {
        question != L("My written question") && ![Kind.explain, .solve].map(Self.title).contains(question) && !Self.ready.contains(question)
    }

    /// Only once.
    func canKeep(_ question: String) -> Bool { isOwn(question) && !kept.contains(question) }

    func keep(_ question: String) {
        guard canKeep(question) else { return }
        kept.append(question)
        defaults.set(kept, forKey: Self.questionsKey)
    }

    func forget(_ question: String) {
        kept.removeAll { $0 == question }
        defaults.set(kept, forKey: Self.questionsKey)
    }

    // MARK: Showing

    /// All answers on one page, in the look of the app. The newest one is at
    /// the end, below its question.
    var html: String {
        turns.map { turn in
            (turn.question.isEmpty ? "" : "<p class=\"question\" dir=\"auto\">\(AnswerText.escaped(turn.question))</p>") + turn.answer.html
        }.joined(separator: "<hr>")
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
            var new = Line(style: line.start.style)
            for piece in line.pieces {
                switch piece {
                case .words(let words): new.parts.append(.init(text: words))
                case .formula(let tex): new.parts.append(.init(try await Formula(tex, pictures: pictures, folder: folder)))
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
        }
    }
}
