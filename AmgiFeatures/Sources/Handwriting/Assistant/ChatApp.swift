//
//  ChatApp.swift
//  Handwriting
//

package import Foundation
import Theme

/// A chat that somebody uses in the browser or in its own app. Nobody can ask
/// it from here, but one picture with the question in it can be pasted there.
package enum ChatApp: String, CaseIterable, Identifiable, Sendable {
    case chatGPT, gemini, claude

    package var id: String { rawValue }

    package var name: String {
        switch self {
        case .chatGPT: "ChatGPT"
        case .gemini: "Gemini"
        case .claude: "Claude"
        }
    }

    /// Opens the app when it is there. Nothing of the question is in it.
    package var page: URL? {
        switch self {
        case .chatGPT: URL(string: "https://chatgpt.com/")
        case .gemini: URL(string: "https://gemini.google.com/app")
        case .claude: URL(string: "https://claude.ai/new")
        }
    }

    /// What is printed above the piece.
    package static func words(of question: AssistantQuestion) -> String {
        AssistantWords.text(of: question) + "\n" + L("Use simple English and short sentences.")
    }
}
