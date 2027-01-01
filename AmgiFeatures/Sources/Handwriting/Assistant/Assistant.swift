//
//  Assistant.swift
//  Handwriting
//

package import Foundation
import Synchronization
import Theme

/// Somebody who looks at a picture and answers in words: a program on my own
/// computer, or a service on the internet.
package protocol Assistant: Sendable {
    /// Only whether it is there. Quick, and it costs nothing.
    func check() async throws
    /// Someone wants to know whether it works.
    func tryOut() async throws
    func answer(_ question: AssistantQuestion) async throws -> AssistantAnswer
    /// The LaTeX of each picture. Empty where nothing was found.
    func read(_ pictures: [Data]) async throws -> [String]
}

package extension Assistant {
    func tryOut() async throws { try await check() }
}

package struct AssistantAnswer: Equatable, Sendable {
    package let text: String
    /// The name of the one who wrote it, for a sentence.
    package let who: String

    package init(text: String, who: String) {
        self.text = text
        self.who = who
    }
}

package struct AssistantQuestion: Equatable, Sendable {
    package enum Kind: String, Codable, Sendable {
        case explain, solve
        /// In my own words.
        case own
    }

    package struct Turn: Codable, Equatable, Sendable {
        package let question: String
        package let answer: String

        package init(question: String, answer: String) {
            self.question = question
            self.answer = answer
        }
    }

    package var kind: Kind
    /// Only of an `own` question.
    package var words: String
    /// PNG files.
    package var pictures: [Data]
    /// The name of the subject it is about.
    package var topic: String
    package var earlier: [Turn]
    /// Instructions from a prompt shortcut, separate from answer-language rules.
    package var userInstructions = ""
    package var instructions = ""

    package init(_ kind: Kind, words: String = "", pictures: [Data] = [], topic: String = "", earlier: [Turn] = []) {
        self.kind = kind
        self.words = words
        self.pictures = pictures
        self.topic = topic
        self.earlier = earlier
    }
}

/// Who can answer. The first one is asked first.
package enum AssistantKind: String, CaseIterable, Identifiable, Sendable {
    case computer, gemini, groq, openRouter, nvidia, own

    package static let key = "assistant.choice"

    package var id: String { rawValue }

    package var name: String {
        switch self {
        case .computer: L("My Computer")
        case .gemini: "Gemini"
        case .groq: "Groq"
        case .openRouter: "OpenRouter"
        case .nvidia: "NVIDIA"
        case .own: L("Another Service")
        }
    }

    package var symbol: String {
        switch self {
        case .computer: "desktopcomputer"
        case .gemini: "sparkles"
        case .groq: "bolt"
        case .openRouter: "arrow.triangle.branch"
        case .nvidia: "cpu"
        case .own: "server.rack"
        }
    }

    package var isSetUp: Bool {
        switch self {
        case .computer: ComputerLink.saved != nil
        case .gemini: GeminiKey.value != nil
        case .groq, .openRouter, .nvidia, .own: ServiceLink.saved(self) != nil
        }
    }

    package func assistant() throws -> any Assistant {
        switch self {
        case .computer:
            guard let link = ComputerLink.saved else { throw AssistantError.notSetUp }
            return ComputerAssistant(link: link)
        case .gemini:
            guard let key = GeminiKey.value else { throw AssistantError.notSetUp }
            return GeminiAssistant(key: key)
        case .groq, .openRouter, .nvidia, .own:
            guard let link = ServiceLink.saved(self) else { throw AssistantError.notSetUp }
            return ServiceAssistant(kind: self, link: link)
        }
    }

    /// The one that someone wants first, then the others that are set up.
    package static func order(_ defaults: UserDefaults = .standard, isSetUp: (AssistantKind) -> Bool = \.isSetUp) -> [AssistantKind] {
        let first = defaults.string(forKey: key).flatMap(AssistantKind.init)
        return ([first].compactMap(\.self) + allCases.filter { $0 != first }).filter(isSetUp)
    }
}

package enum AssistantError: LocalizedError, Equatable {
    case notSetUp, notThere, wrongKey, clock, signedOut, usedUp, noProgram, tooSlow, noInternet, away, noModel, notAllowed, busy, checkDown, cannotSee, badAnswer

    /// Also when a service said it in its own words.
    package static func of(_ error: any Error) -> AssistantError? { error as? AssistantError ?? (error as? ServiceRefusal)?.problem }

    /// The words of the helper on the computer.
    init(problem: String) {
        self = switch problem {
        case "clock": .clock
        case "signed-out": .signedOut
        case "used-up": .usedUp
        case "no-claude": .noProgram
        case "slow": .tooSlow
        default: .badAnswer
        }
    }

    /// When this iPad had to read a formula alone.
    var whileReading: String {
        switch self {
        case .notThere: L("Your computer does not answer, so it was read on this iPad.")
        case .noInternet: L("No internet, so it was read on this iPad.")
        default: localizedDescription
        }
    }

    package var errorDescription: String? {
        switch self {
        case .notSetUp: L("Nobody can answer yet. Choose who should do it.")
        case .notThere: L("Your computer does not answer. Is it on, is the helper running, and are both in the same Wi-Fi?")
        case .wrongKey: L("The key is not right any more. Connect it once more in Settings.")
        case .clock: L("The clocks of this iPad and your computer are too far apart.")
        case .signedOut: L("The AI program on your computer is signed out. Open it there and sign in.")
        case .usedUp: L("Nothing is left for now. Try it again later, or set up one more in Who Answers.")
        case .noProgram: L("No AI program was found on your computer.")
        case .tooSlow: L("The answer took too long. Try a smaller piece.")
        case .noInternet: L("There is no internet right now.")
        case .away: L("The service does not answer right now.")
        case .noModel: L("The service has no such model for your key. Choose another one in Who Answers.")
        case .notAllowed: L("The key is right, but your account may not use this model. Choose another one in Who Answers, or ask the service to allow it.")
        case .busy: L("This model can't answer right now. Try it again later, or choose another one in Who Answers.")
        case .checkDown: L("The service can't check pictures right now, so it reads none. Try it again later, or choose another service in Who Answers.")
        case .cannotSee: L("It answers, but it can't see pictures. Choose a model that can.")
        case .badAnswer: L("The answer could not be read. Try it once more.")
        }
    }
}

/// A service said no. What it said is for someone who wants to know exactly.
package struct ServiceRefusal: LocalizedError, Equatable {
    package let problem: AssistantError
    /// The number and the words, as they came.
    package let details: String

    package var errorDescription: String? { problem.errorDescription }

    package init(_ problem: AssistantError, details: String) {
        self.problem = problem
        self.details = details
    }
}

/// Knows for a minute who was there, so that not every question has to look.
package enum AssistantDesk {
    package typealias Maker = @Sendable (AssistantKind) throws -> any Assistant

    private static let seen = Mutex<[AssistantKind: Date]>([:])
    /// Those with nothing left are asked last for a while.
    private static let resting = Mutex<[AssistantKind: Date]>([:])
    private static let rest: TimeInterval = 600

    /// The first one of `kinds` that is there.
    package static func first(of kinds: [AssistantKind], make: Maker = { try $0.assistant() }) async throws -> (kind: AssistantKind, assistant: any Assistant) {
        var problem: any Error = AssistantError.notSetUp
        for kind in kinds {
            do {
                let assistant = try make(kind)
                if seen.withLock({ $0[kind] }).map({ Date.now.timeIntervalSince($0) < 60 }) != true {
                    try await assistant.check()
                    seen.withLock { $0[kind] = .now }
                }
                return (kind, assistant)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                forget(kind)
                // What is wrong with the first choice helps most.
                if problem as? AssistantError == .notSetUp { problem = error }
            }
        }
        throw problem
    }

    /// Asks one after the other until somebody answers.
    package static func answer(_ question: AssistantQuestion, by kinds: [AssistantKind], make: @escaping Maker = { try $0.assistant() }) async throws -> AssistantAnswer {
        let tired = resting.withLock { resting in Set(kinds.filter { resting[$0].map { Date.now.timeIntervalSince($0) < rest } == true }) }
        var left = kinds.filter { !tired.contains($0) } + kinds.filter(tired.contains)
        var problem: (any Error)?
        while !left.isEmpty {
            let found: (kind: AssistantKind, assistant: any Assistant)
            do {
                found = try await first(of: left, make: make)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw problem ?? error
            }
            left = Array(left.drop { $0 != found.kind }.dropFirst())
            do {
                return try await found.assistant.answer(question)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                forget(found.kind)
                if AssistantError.of(error) == .usedUp { resting.withLock { $0[found.kind] = .now } }
                problem = problem ?? error
                // Whoever waited two minutes does not wait two more.
                if AssistantError.of(error) == .tooSlow { break }
            }
        }
        throw problem ?? AssistantError.notSetUp
    }

    /// It did not answer, or its key is another one: look again next time.
    package static func forget(_ kind: AssistantKind) {
        seen.withLock { $0[kind] = nil }
        resting.withLock { $0[kind] = nil }
    }
}
