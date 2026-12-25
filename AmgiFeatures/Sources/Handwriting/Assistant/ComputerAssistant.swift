//
//  ComputerAssistant.swift
//  Handwriting
//

import Foundation

/// Claude on my own computer. The helper there gives it the pictures and the
/// question, and nothing else.
struct ComputerAssistant: Assistant {
    let link: ComputerLink
    var session = URLSession.shared

    private struct Message: Encodable {
        let id: String
        let time: Double
        let task: String
        var text = ""
        var topic = ""
        var pictures: [Data] = []
        var earlier: [AssistantQuestion.Turn] = []
    }

    private struct Answer: Decodable {
        let answer: String?
        let formulas: [String]?
        let problem: String?
    }

    func check() async throws { _ = try await send("hello", patience: 3) }

    func answer(_ question: AssistantQuestion) async throws -> String {
        let found = try await send(question.kind.rawValue, patience: 160) {
            $0.text = question.words
            $0.topic = question.topic
            $0.pictures = question.pictures
            $0.earlier = question.earlier
        }
        guard let answer = found.answer, !answer.isEmpty else { throw AssistantError.badAnswer }
        return answer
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
