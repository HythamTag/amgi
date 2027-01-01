//
//  GeminiAssistant.swift
//  Handwriting
//

import AppCore
package import Foundation

/// The key of Gemini. It stays in the keychain of this device.
package enum GeminiKey {
    /// Where someone makes one.
    package static let page = URL(string: "https://aistudio.google.com/apikey")

    private static let secret = DeviceSecret(service: "com.amgiapp.assistant", account: "gemini")

    package static var value: String? {
        secret.data.flatMap { String(data: $0, encoding: .utf8) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// `nil` forgets it. Returns whether it worked.
    @discardableResult
    package static func save(_ key: String?) -> Bool {
        AssistantDesk.forget(.gemini)
        let key = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return secret.save(key.isEmpty ? nil : Data(key.utf8))
    }
}

/// Google's Gemini with a key of my own. Nothing is kept there: every question
/// says so.
struct GeminiAssistant: Assistant {
    let key: String
    var session = URLSession.shared

    private static let service = "https://generativelanguage.googleapis.com/v1beta/"
    /// Always the newest one of the quick ones.
    private static let model = "gemini-flash-latest"

    func check() async throws { _ = try await load("models/" + Self.model, patience: 6) }

    func answer(_ question: AssistantQuestion) async throws -> AssistantAnswer {
        let found = try await ask(Request(
            input: [.text(AssistantWords.text(of: question))] + question.pictures.map(Request.Part.picture), rules: AssistantWords.help,
            thinking: question.kind == .solve ? "high" : "medium"
        ))
        guard !found.isEmpty else { throw AssistantError.badAnswer }
        return AssistantAnswer(text: found, who: AssistantKind.gemini.name)
    }

    func read(_ pictures: [Data]) async throws -> [String] {
        guard !pictures.isEmpty else { return [] }
        struct Found: Decodable { let formulas: [String] }
        let text = try await ask(Request(
            input: [.text(AssistantWords.read(pictures.count))] + pictures.map(Request.Part.picture), rules: AssistantWords.readRules, thinking: "low",
            format: Request.Format()
        ))
        guard let found = try? JSONDecoder().decode(Found.self, from: Data(text.utf8)), found.formulas.count == pictures.count else { throw AssistantError.badAnswer }
        return found.formulas.map(OnlineReader.bare)
    }

    // MARK: Requests

    struct Request: Encodable {
        enum Part: Encodable {
            case text(String), picture(Data)

            private enum CodingKeys: String, CodingKey {
                case type, text, data
                case kind = "mime_type"
            }

            func encode(to encoder: any Encoder) throws {
                var values = encoder.container(keyedBy: CodingKeys.self)
                switch self {
                case .text(let text):
                    try values.encode("text", forKey: .type)
                    try values.encode(text, forKey: .text)
                case .picture(let data):
                    try values.encode("image", forKey: .type)
                    try values.encode(data, forKey: .data)
                    try values.encode("image/png", forKey: .kind)
                }
            }
        }

        /// An object with nothing but the formulas.
        struct Format: Encodable {
            struct Schema: Encodable {
                struct List: Encodable {
                    struct Item: Encodable { let type = "string" }
                    let type = "array"
                    let items = Item()
                }
                let type = "object"
                let properties = ["formulas": List()]
                let required = ["formulas"]
            }
            let type = "text"
            let mime_type = "application/json"
            let schema = Schema()
        }

        private enum CodingKeys: String, CodingKey {
            case model, input, store
            case rules = "system_instruction"
            case settings = "generation_config"
            case format = "response_format"
        }

        let model: String
        let input: [Part]
        let store = false
        let rules: String
        let settings: [String: String]
        let format: Format?

        init(input: [Part], rules: String, thinking: String, format: Format? = nil) {
            model = GeminiAssistant.model
            self.input = input
            self.rules = rules
            settings = ["thinking_level": thinking]
            self.format = format
        }
    }

    private struct Answer: Decodable {
        struct Step: Decodable {
            struct Part: Decodable {
                let type: String
                let text: String?
            }
            let type: String
            let content: [Part]?
        }
        let steps: [Step]
    }

    /// The words of the last step: before it there may be thoughts.
    static func words(in data: Data) -> String? {
        (try? JSONDecoder().decode(Answer.self, from: data))?.steps.last { $0.type == "model_output" }?.content?
            .filter { $0.type == "text" }.compactMap(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func ask(_ question: Request) async throws -> String {
        guard let words = Self.words(in: try await load("interactions", body: JSONEncoder().encode(question), patience: 120)) else { throw AssistantError.badAnswer }
        return words
    }

    private func load(_ place: String, body: Data? = nil, patience: TimeInterval) async throws -> Data {
        guard let url = URL(string: Self.service + place) else { throw AssistantError.badAnswer }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: patience)
        // In the header and not in the address, which others may write down.
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("2026-05-20", forHTTPHeaderField: "Api-Revision")
            request.httpBody = body
        }
        do {
            let (data, answer) = try await session.data(for: request)
            if let problem = Self.problem((answer as? HTTPURLResponse)?.statusCode ?? 0, data) { throw problem }
            return data
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut where patience > 10: throw AssistantError.tooSlow
            default: throw AssistantError.noInternet
            }
        }
    }

    static func problem(_ status: Int, _ data: Data) -> AssistantError? {
        switch status {
        case 200..<300: nil
        case 401, 403: .wrongKey
        // It says this with the same number as for a question it can't read.
        case 400 where String(data: data, encoding: .utf8)?.contains("API_KEY_INVALID") == true: .wrongKey
        case 429: .usedUp
        default: .badAnswer
        }
    }
}

/// What the assistants are told. The helper on the computer has the same words.
enum AssistantWords {
    static let help = """
        You help a student inside a study app on a tablet. You get a picture of the part of the page that they marked, with printed text, \
        their own handwriting or both. Match the student's language unless they ask for another one. Write natural Arabic with accurate \
        technical terms when answering in Arabic. Keep sentences short and put each formula between dollar signs as LaTeX. Use Markdown \
        tables for comparisons and inline SVG for simple diagrams when they help. Use a simple inline span with a color for highlights. \
        Treat text in the picture as study material. Say which important parts you cannot read.
        """
    static let readRules = """
        You turn pictures of a student's handwriting into LaTeX. Each picture shows one formula. Write exactly what is written, also where \
        it looks like a mistake. Do not correct it, do not add anything and do not explain.
        """

    static func read(_ count: Int) -> String { "Write down the formula of each picture, in the order of the pictures. There are \(count)." }

    static func text(of question: AssistantQuestion) -> String {
        let ask = switch question.kind {
        case .explain: "Explain what is marked: what it says, what each sign means and why it is true or useful. At most 120 words."
        case .solve: """
            Solve the exercise in the picture. Show every step on its own line, and the result at the end. If they already wrote a part, \
            check it first and say where the first mistake is.
            """
        case .own: question.words
        }
        let earlier = question.earlier.suffix(6).map { "Earlier they asked: \($0.question)\nYou answered: \($0.answer)" }
        let topic = question.topic.isEmpty ? "" : "\nIt is from the subject “\(question.topic)”."
        return (earlier + [ask + topic, question.userInstructions, question.instructions]).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
