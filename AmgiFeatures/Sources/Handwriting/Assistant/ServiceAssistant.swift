//
//  ServiceAssistant.swift
//  Handwriting
//

import AppCore
package import Foundation
import OSLog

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
        case .nvidia:
            address = "https://" + Self.nvidia + "/v1"
            model = Self.nvidiaModels[0]
        case .computer, .gemini, .own:
            address = ""
            model = ""
        }
    }

    private static let nvidia = "integrate.api.nvidia.com"
    /// Those there that can see pictures, the best one first. The names are
    /// from its own pages, and not every key may ask all of them.
    package static let nvidiaModels = ["nvidia/nemotron-3.5-super-vl-120b-a12b", "qwen/qwen4-35b-a3b", "nvidia/nemotron-3-nano-omni-30b-a3b-reasoning"]

    package var isNVIDIA: Bool { URL(string: address)?.host() == Self.nvidia }

    /// Without spaces and signs that nobody sees, and with plain hyphens: a
    /// service takes only the exact name.
    package static func tidiedModel(_ name: String) -> String {
        var signs = String.UnicodeScalarView()
        for sign in name.unicodeScalars {
            switch sign.properties.generalCategory {
            case .dashPunctuation: signs.append("-")
            case .spaceSeparator, .lineSeparator, .paragraphSeparator, .control, .format: break
            default: signs.append(sign)
            }
        }
        return String(signs)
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
        switch kind {
        // Before it had a place of its own, people typed its address.
        case .nvidia: stored(.nvidia) ?? stored(.own).flatMap { $0.isNVIDIA ? $0 : nil }
        case .own: stored(.own).flatMap { $0.isNVIDIA ? nil : $0 }
        default: stored(kind)
        }
    }

    private static func stored(_ kind: AssistantKind) -> ServiceLink? {
        guard var link = secret(kind).data.flatMap({ try? JSONDecoder().decode(ServiceLink.self, from: $0) }) else { return nil }
        link.model = tidiedModel(link.model)
        return link
    }

    /// `nil` forgets it. Returns whether it worked.
    @discardableResult
    package static func save(_ link: ServiceLink?, for kind: AssistantKind) -> Bool {
        AssistantDesk.forget(kind)
        if kind == .nvidia, stored(.own)?.isNVIDIA == true { secret(.own).save(nil) }
        return secret(kind).save(link.flatMap { try? JSONEncoder().encode($0) })
    }
}

/// Groq, OpenRouter, NVIDIA, or any other one that talks like most of them do.
struct ServiceAssistant: Assistant {
    let kind: AssistantKind
    let link: ServiceLink
    var session = URLSession.shared
    var pause = Duration.seconds(2)
    /// Another model answered than the one that was asked first.
    var keep: @Sendable (ServiceLink) -> Void = { ServiceLink.save($0, for: .nvidia) }

    func check() async throws { _ = try await load(kind == .openRouter ? "key" : "models", patience: 8) }

    /// Some services show their models to anybody, so only an answer says that
    /// the key and the model are right.
    func tryOut() async throws {
        guard kind == .own || kind == .nvidia else { return try await check() }
        let question = AssistantQuestion(.own, words: "Which digit is in the picture? Answer with this digit only.", pictures: [Self.seven])
        let seen: AssistantAnswer
        do {
            // Somebody looks at a wheel meanwhile.
            seen = try await answer(question, patience: kind == .nvidia ? 30 : 120)
        } catch AssistantError.tooSlow {
            throw AssistantError.away
        }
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

    /// The names of all its models. Not all of them can see.
    func models() async throws -> [String] {
        struct Found: Decodable {
            struct Model: Decodable { let id: String }
            let data: [Model]
        }
        return try JSONDecoder().decode(Found.self, from: try await load("models", patience: 15)).data.map(\.id).sorted()
    }

    func answer(_ question: AssistantQuestion) async throws -> AssistantAnswer { try await answer(question, patience: 120) }

    private func answer(_ question: AssistantQuestion, patience: TimeInterval) async throws -> AssistantAnswer {
        guard kind == .nvidia else { return try await answer(question, by: link.model, patience: patience) }
        // It has a few free ones, and closes some of them for some keys.
        var first: (any Error)?
        for model in [link.model] + ServiceLink.nvidiaModels.filter({ $0 != link.model }) {
            do {
                let answer = try await answer(question, by: model, patience: first == nil ? patience : min(patience, 20))
                if let first, AssistantError.of(first) != .busy {
                    var new = link
                    new.model = model
                    keep(new)
                }
                return answer
            } catch {
                // Not `checkDown`: all of them wait for the same check.
                guard let problem = AssistantError.of(error), [.noModel, .notAllowed, .busy].contains(problem) else { throw first ?? error }
                first = first ?? error
            }
        }
        throw first ?? AssistantError.noModel
    }

    private func answer(_ question: AssistantQuestion, by model: String, patience: TimeInterval) async throws -> AssistantAnswer {
        let place = kind == .openRouter ? "responses" : "chat/completions", body = try body(for: question, by: model)
        let data: Data
        do {
            data = try await load(place, body: body, patience: patience)
        } catch let error where AssistantError.of(error) == .busy {
            // Often there is a place a moment later.
            try await Task.sleep(for: pause)
            data = try await load(place, body: body, patience: patience)
        }
        guard let words = Self.words(in: data), !words.isEmpty else { throw AssistantError.badAnswer }
        return AssistantAnswer(text: words, who: kind == .own ? link.model : kind.name)
    }

    /// Nobody measured how well these read handwriting, so they are not asked.
    func read(_ pictures: [Data]) async throws -> [String] { throw AssistantError.notSetUp }

    // MARK: Requests

    func body(for question: AssistantQuestion, by model: String? = nil) throws -> Data {
        let model = model ?? link.model
        let text = AssistantWords.text(of: question)
        let pictures = question.pictures.map { "data:image/png;base64," + $0.base64EncodedString() }
        // Pictures go through another door at OpenRouter.
        if kind == .openRouter { return try JSONEncoder().encode(Responses(model: model, rules: AssistantWords.help, text: text, pictures: pictures, keepsNothing: link.keepsNothing)) }
        return try JSONEncoder().encode(Chat(model: model, rules: AssistantWords.help, text: text, pictures: pictures, max_tokens: kind == .nvidia ? 16384 : nil))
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
        /// Some of NVIDIA's think for so long that the answer is cut off
        /// without this. Others don't know it.
        let max_tokens: Int?

        init(model: String, rules: String, text: String, pictures: [String], max_tokens: Int?) {
            self.model = model
            self.max_tokens = max_tokens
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

    /// - Parameter answer: some services say there what is wrong.
    static func problem(_ status: Int, _ answer: Data = Data()) -> AssistantError? {
        let words = String(decoding: answer.prefix(2000), as: UTF8.self)
        // NVIDIA knows the model, but not everyone may ask it.
        if status == 404, words.contains("for account") { return .notAllowed }
        if status == 503, words.contains("safety screening") { return .checkDown }
        return switch status {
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

    /// Its number and its words, never with the key.
    static func details(_ status: Int, _ answer: Data, from url: URL, key: String) -> String {
        var words = String(decoding: answer.prefix(1000), as: UTF8.self).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if !key.isEmpty { words = words.replacingOccurrences(of: key, with: "…") }
        return "\(status), \(url.host() ?? "")\(url.path()): " + (words.isEmpty ? "–" : String(words.prefix(300)))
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
            let status = (answer as? HTTPURLResponse)?.statusCode ?? 0
            if let problem = Self.problem(status, data) {
                let details = Self.details(status, data, from: url, key: link.key)
                Log.reader.error("\(kind.rawValue, privacy: .public) \(link.model, privacy: .public) refused: \(details, privacy: .public)")
                // There it means that none of them follows the rules.
                throw ServiceRefusal(kind == .openRouter && problem == .busy ? .noModel : problem, details: details)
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
