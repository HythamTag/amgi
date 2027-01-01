//
//  ComputerAssistant.swift
//  Handwriting
//

import Foundation

/// The AI programs on my own computer: Claude, ChatGPT and Gemini. The helper
/// there gives one of them the pictures and the question, and nothing else.
struct ComputerAssistant: Assistant {
    enum Program: String, CaseIterable, Identifiable {
        case claude, chatGPT = "chatgpt", gemini

        static let key = "assistant.program"
        /// The one that is asked first. The helper goes on to the others.
        static var first: Program { UserDefaults.standard.string(forKey: key).flatMap(Program.init) ?? .claude }

        var id: String { rawValue }

        var name: String {
            switch self {
            case .claude: "Claude"
            case .chatGPT: "ChatGPT"
            case .gemini: "Gemini"
            }
        }
    }

    let link: ComputerLink
    var session = URLSession.shared

    private struct Message: Encodable {
        let id: String
        let time: Double
        let task: String
        let who = Program.first.rawValue
        var text = ""
        var topic = ""
        var pictures: [Data] = []
        var earlier: [AssistantQuestion.Turn] = []
    }

    private struct Answer: Decodable {
        let answer: String?
        let who: String?
        let programs: [String]?
        let formulas: [String]?
        let problem: String?
    }

    func check() async throws { _ = try await send("hello", patience: 3) }

    /// Those that the computer has.
    func programs() async throws -> [Program] { (try await send("hello", patience: 3).programs ?? ["claude"]).compactMap(Program.init) }

    func answer(_ question: AssistantQuestion) async throws -> AssistantAnswer {
        let found = try await send(question.kind.rawValue, patience: 160) {
            $0.text = Self.words(of: question)
            $0.topic = question.topic
            $0.pictures = question.pictures
            $0.earlier = question.earlier
        }
        guard let answer = found.answer, !answer.isEmpty else { throw AssistantError.badAnswer }
        return AssistantAnswer(text: answer, who: (found.who.flatMap(Program.init) ?? .claude).name)
    }

    static func words(of question: AssistantQuestion) -> String {
        [question.words, question.userInstructions, question.instructions].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    func read(_ pictures: [Data]) async throws -> [String] {
        guard !pictures.isEmpty else { return [] }
        let found = try await send("read", patience: 60) { $0.pictures = pictures }
        guard let formulas = found.formulas, formulas.count == pictures.count else { throw AssistantError.badAnswer }
        return formulas.map(OnlineReader.bare)
    }

    private func send(_ task: String, patience: TimeInterval, change: (inout Message) -> Void = { _ in }) async throws -> Answer {
        guard let url = URL(string: "http://\(link.host):\(link.port)/ask") else { throw AssistantError.wrongKey }
        var message = Message(id: UUID().uuidString, time: Date.now.timeIntervalSince1970, task: task)
        change(&message)
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: patience)
        request.httpMethod = "POST"
        request.httpBody = try link.seal(JSONEncoder().encode(message), as: "amgi question")
        let data: Data, status: Int
        do {
            let (body, answer) = try await session.data(for: request)
            (data, status) = (body, (answer as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut where patience > 10: throw AssistantError.tooSlow
            default: throw AssistantError.notThere
            }
        }
        switch status {
        case 200: break
        case 403: throw AssistantError.wrongKey
        // Something else lives at this address.
        default: throw AssistantError.notThere
        }
        guard let found = try? JSONDecoder().decode(Answer.self, from: link.open(data, as: "amgi answer " + message.id)) else { throw AssistantError.wrongKey }
        if let problem = found.problem { throw AssistantError(problem: problem) }
        return found
    }
}
