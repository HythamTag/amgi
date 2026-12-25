//
//  Assistant.swift
//  Handwriting
//

package import Foundation
import Synchronization
import Theme

/// Somebody who looks at a picture and answers in words: Claude on my own
/// computer, or Gemini on the internet.
package protocol Assistant: Sendable {
    /// Only whether it is there. Quick, and it costs nothing.
    func check() async throws
    func answer(_ question: AssistantQuestion) async throws -> String
    /// The LaTeX of each picture. Empty where nothing was found.
    func read(_ pictures: [Data]) async throws -> [String]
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
    case computer, gemini

    package static let key = "assistant.choice"

    package var id: String { rawValue }

    package var name: String {
        switch self {
        case .computer: L("Claude on My Computer")
        case .gemini: "Gemini"
        }
    }

    /// Only the one who answers, for a sentence.
    package var who: String {
        switch self {
        case .computer: "Claude"
        case .gemini: "Gemini"
        }
    }

    package var symbol: String {
        switch self {
        case .computer: "desktopcomputer"
        case .gemini: "sparkles"
        }
    }

    package var isSetUp: Bool {
        switch self {
        case .computer: ComputerLink.saved != nil
        case .gemini: GeminiKey.value != nil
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
        }
    }

    /// The one that someone wants first, then the others that are set up.
    package static func order(_ defaults: UserDefaults = .standard, isSetUp: (AssistantKind) -> Bool = \.isSetUp) -> [AssistantKind] {
        let first = defaults.string(forKey: key).flatMap(AssistantKind.init)
        return ([first].compactMap(\.self) + allCases.filter { $0 != first }).filter(isSetUp)
    }
}

package enum AssistantError: LocalizedError, Equatable {
    case notSetUp, notThere, wrongKey, clock, signedOut, usedUp, noProgram, tooSlow, noInternet, badAnswer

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
        case .signedOut: L("Claude is signed out on your computer. Open it there and sign in.")
        case .usedUp: L("Nothing is left for now. Try it again later, or choose someone else in Settings.")
        case .noProgram: L("The Claude program was not found on your computer.")
        case .tooSlow: L("The answer took too long. Try a smaller piece.")
        case .noInternet: L("There is no internet right now.")
        case .badAnswer: L("The answer could not be read. Try it once more.")
        }
    }
}

/// Knows for a minute who was there, so that not every question has to look.
package enum AssistantDesk {
    private static let seen = Mutex<[AssistantKind: Date]>([:])

    /// The first one of `kinds` that is there.
    package static func first(of kinds: [AssistantKind], make: (AssistantKind) throws -> any Assistant = { try $0.assistant() }) async throws -> (kind: AssistantKind, assistant: any Assistant) {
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

    /// It did not answer: look again next time.
    package static func forget(_ kind: AssistantKind) { seen.withLock { $0[kind] = nil } }
}
