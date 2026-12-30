//
//  ServiceAssistant.swift
//  Handwriting
//

import AppCore
package import Foundation

/// A service on the internet with a key of my own. It stays in the keychain of
/// this device.
package struct ServiceLink: Codable, Equatable, Sendable {
    package var address: String
    package var model: String
    package var key: String
    /// Asks only models that keep nothing and learn nothing from it.
    package var keepsNothing = true

    /// - Parameter kind: one that is asked over the internet with a key.
    package init(_ kind: AssistantKind, key: String = "") {
        self.key = key
        switch kind {
        case .groq:
            address = "https://api.groq.com/openai/v1"
            model = "qwen/qwen3.8-27b"
        case .openRouter:
            address = "https://openrouter.ai/api/v1"
            // It looks for a free one that can see pictures.
            model = "openrouter/free"
        case .computer, .gemini, .own:
            address = ""
            model = ""
        }
    }

    /// Without what people copy along with an address. `nil` when it is none,
    /// or when the key would go over the internet unlocked.
    package static func tidied(_ address: String) -> String? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        if text.hasSuffix("/chat/completions") { text.removeLast("/chat/completions".count) }
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), let host = url.host(), !host.isEmpty, url.user() == nil, url.query() == nil else { return nil }
        switch url.scheme {
        case "https": return text
        case "http" where isAtHome(host): return text
        default: return nil
        }
    }

    private static func isAtHome(_ host: String) -> Bool {
        if host == "localhost" || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
        guard parts.count == 4, host.split(separator: ".").count == 4 else { return false }
        return parts[0] == 10 || parts[0] == 127 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1]))
    }

    // MARK: The keychain

    private static func secret(_ kind: AssistantKind) -> DeviceSecret { DeviceSecret(service: "com.amgiapp.assistant", account: kind.rawValue) }

    package static func saved(_ kind: AssistantKind) -> ServiceLink? {
        secret(kind).data.flatMap { try? JSONDecoder().decode(ServiceLink.self, from: $0) }
    }

    /// `nil` forgets it. Returns whether it worked.
    @discardableResult
    package static func save(_ link: ServiceLink?, for kind: AssistantKind) -> Bool {
        AssistantDesk.forget(kind)
        return secret(kind).save(link.flatMap { try? JSONEncoder().encode($0) })
    }
}

/// Groq, OpenRouter, or any other one that talks like most of them do.
struct ServiceAssistant: Assistant {
    let kind: AssistantKind
    let link: ServiceLink
    var session = URLSession.shared
    var pause = Duration.seconds(2)

    func check() async throws { _ = try await load(kind == .openRouter ? "key" : "models", patience: 8) }

    /// Some services show their models to anybody, so only an answer says that
    /// the key and the model are right.
    func tryOut() async throws {
        guard kind == .own else { return try await check() }
        let seen = try await answer(AssistantQuestion(.own, words: "Which digit is in the picture? Answer with this digit only.", pictures: [Self.seven]))
        guard seen.text.contains("7") || seen.text.localizedCaseInsensitiveContains("seven") else { throw AssistantError.cannotSee }
    }

    /// A small picture of a 7.
    static let seven = Data(base64Encoded: """
        iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAAAAACPAi4CAAAAkklEQVR42u3W0QrAIAgF0Bz7/1++e96W6TJvMOwx6HKUkgQtto5WARXwi4DzuSHmEUQFsr8H
        Eg3A0hIEn+nY1sQugCnoA4gCBcATaACaQAWwBDqAJBgAXAGy6DViNmBUAKWJYwBBYADyBRYgXWACsgU2IFngAOQKPIBUgQvw/ifeJpBE7wFgAcweIDwPKqAC
        POsCRW4bfhCpdUEAAAAASUVORK5CYII=
        """, options: .ignoreUnknownCharacters) ?? Data()

    /// How many free questions are left today. Only OpenRouter tells it.
    func left() async -> Int? {
        struct Found: Decodable {
            struct State: Decodable { let free_model_daily_requests: Day? }
            struct Day: Decodable { let remaining: Int? }
            let data: State
        }
        guard kind == .openRouter, let data = try? await load("key", patience: 8) else { return nil }
        return (try? JSONDecoder().decode(Found.self, from: data))?.data.free_model_daily_requests?.remaining
    }

    func answer(_ question: AssistantQuestion) async throws -> AssistantAnswer {
        let place = kind == .openRouter ? "responses" : "chat/completions", body = try body(for: question)
        let data: Data
        do {
            data = try await load(place, body: body, patience: 120)
        } catch AssistantError.busy {
            // Often there is a place a moment later.
            try await Task.sleep(for: pause)
            data = try await load(place, body: body, patience: 120)
        }
        guard let words = Self.words(in: data), !words.isEmpty else { throw AssistantError.badAnswer }
        return AssistantAnswer(text: words, who: kind == .own ? link.model : kind.name)
    }

    /// Nobody measured how well these read handwriting, so they are not asked.
    func read(_ pictures: [Data]) async throws -> [String] { throw AssistantError.notSetUp }

    // MARK: Requests

    func body(for question: AssistantQuestion) throws -> Data {
        let text = AssistantWords.text(of: question)
        let pictures = question.pictures.map { "data:image/png;base64," + $0.base64EncodedString() }
        // Pictures go through another door at OpenRouter.
        if kind == .openRouter { return try JSONEncoder().encode(Responses(model: link.model, rules: AssistantWords.help, text: text, pictures: pictures, keepsNothing: link.keepsNothing)) }
        return try JSONEncoder().encode(Chat(model: link.model, rules: AssistantWords.help, text: text, pictures: pictures))
    }

    private struct Chat: Encodable {
        struct Message: Encodable {
            let role: String
            let content: [Part]
        }

        struct Part: Encodable {
            struct Address: Encodable { let url: String }
            let type: String
            var text: String?
            var image_url: Address?
        }

        let model: String
        let messages: [Message]

        init(model: String, rules: String, text: String, pictures: [String]) {
            self.model = model
            messages = [
                Message(role: "system", content: [Part(type: "text", text: rules)]),
                Message(role: "user", content: [Part(type: "text", text: text)] + pictures.map { Part(type: "image_url", image_url: .init(url: $0)) }),
            ]
        }
    }

    private struct Responses: Encodable {
        struct Message: Encodable {
            let role = "user"
            let content: [Part]
        }

        struct Part: Encodable {
            let type: String
            var text: String?
            var image_url: String?
        }

        struct Provider: Encodable { let data_collection: String }

        let model: String
        let input: [Message]
        let provider: Provider

        init(model: String, rules: String, text: String, pictures: [String], keepsNothing: Bool) {
            self.model = model
            input = [Message(content: [Part(type: "input_text", text: rules + "\n\n" + text)] + pictures.map { Part(type: "input_image", image_url: $0) })]
            provider = Provider(data_collection: keepsNothing ? "deny" : "allow")
        }
    }

    // MARK: Answers

    private struct Found: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String? }
            let message: Message
        }

        struct Item: Decodable {
            struct Part: Decodable {
                let type: String
                let text: String?
            }
            let type: String
            let content: [Part]?
        }

        let choices: [Choice]?
        let output: [Item]?
    }

    /// Only the answer. Some models write down their thoughts in front of it.
    static func words(in data: Data) -> String? {
        guard let found = try? JSONDecoder().decode(Found.self, from: data) else { return nil }
        var text = found.choices?.first?.message.content
        if text == nil, let output = found.output {
            let parts: [Found.Item.Part] = output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
            text = parts.filter { $0.type == "output_text" }.compactMap(\.text).joined()
        }
        if let end = text?.range(of: "</think>") { text = text.map { String($0[end.upperBound...]) } }
        return text?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func problem(_ status: Int) -> AssistantError? {
        switch status {
        case 200..<300: nil
        case 401, 403: .wrongKey
        case 402, 429: .usedUp
        case 404, 410: .noModel
        case 503: .busy
        case 408, 504: .tooSlow
        case 500...: .away
        default: .badAnswer
        }
    }

    private func load(_ place: String, body: Data? = nil, patience: TimeInterval) async throws -> Data {
        guard let url = URL(string: link.address + "/" + place) else { throw AssistantError.badAnswer }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: patience)
        if !link.key.isEmpty { request.setValue("Bearer " + link.key, forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        do {
            let (data, answer) = try await session.data(for: request)
            if let problem = Self.problem((answer as? HTTPURLResponse)?.statusCode ?? 0) {
                // There it means that none of them follows the rules.
                throw kind == .openRouter && problem == .busy ? AssistantError.noModel : problem
            }
            return data
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut where patience > 10: throw AssistantError.tooSlow
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: throw AssistantError.noInternet
            default: throw AssistantError.away
            }
        }
    }
}
