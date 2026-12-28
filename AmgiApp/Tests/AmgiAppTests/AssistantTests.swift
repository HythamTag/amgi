import AppShared
import Dependencies
import Foundation
import Testing
import UIKit
@testable import Handwriting
@testable import SubjectsFeature

/// Somebody who explains, solves and reads: Claude on my computer, or Gemini.
@Suite("Assistants")
struct AssistantTests {
    private static let key = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"

    private func computer(_ text: String) -> ComputerLink? { URL(string: text).flatMap(ComputerLink.init) }

    // MARK: The link of a computer

    @Test func theLinkOfTheHelperIsRead() throws {
        let link = try #require(computer("amgi://computer?host=192.168.0.7&port=8377&key=\(Self.key)"))
        #expect(link.host == "192.168.0.7" && link.port == 8377)
        #expect(Array(link.key) == Array(0..<32))
    }

    @Test(arguments: [
        "amgi://computer?host=a&port=8377", "amgi://computer?host=a&port=8377&key=AAEC", "amgi://computer?host=a&port=99999&key=\(key)",
        "amgi://computer?host=a/b&port=1&key=\(key)", "amgi://computer?host=me@evil.com&port=1&key=\(key)", "https://computer?host=a&port=1&key=\(key)",
        "amgi://review?host=a&port=1&key=\(key)", "amgi://computer?host=&port=1&key=\(key)",
    ])
    func anythingElseIsNoLink(_ text: String) { #expect(computer(text) == nil) }

    /// Locked by the helper itself, in Python.
    @Test func aMessageOfTheHelperCanBeOpened() throws {
        let link = try #require(computer("amgi://computer?host=a&port=1&key=\(Self.key)"))
        let message = try #require(Data(base64Encoded: "AAECAwQFBgcICQoLPCC3dbaSp2mve7VEMcsFJ47QtqY1KFuf8/denF28WA=="))
        let open = try link.open(message, as: "amgi answer 7")
        #expect(String(data: open, encoding: .utf8) == #"{"answer":"π"}"#)
        // It is the answer to one question and to no other.
        #expect(throws: AssistantError.wrongKey) { try link.open(message, as: "amgi answer 8") }
        #expect(throws: AssistantError.wrongKey) { try link.open(Data("nothing".utf8), as: "amgi answer 7") }
        let sealed = try link.seal(Data("hello".utf8), as: "amgi question")
        #expect(try link.open(sealed, as: "amgi question") == Data("hello".utf8))
        #expect(try link.seal(Data("hello".utf8), as: "amgi question") != sealed)
    }

    // MARK: Gemini

    @Test func geminiIsToldToKeepNothing() throws {
        let request = GeminiAssistant.Request(input: [.text("Why?"), .picture(Data([1, 2]))], rules: "Be short.", thinking: "low", format: .init())
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        #expect(object["store"] as? Bool == false)
        #expect(object["system_instruction"] as? String == "Be short.")
        #expect((object["generation_config"] as? [String: String]) == ["thinking_level": "low"])
        let input = try #require(object["input"] as? [[String: String]])
        #expect(input == [["type": "text", "text": "Why?"], ["type": "image", "data": "AQI=", "mime_type": "image/png"]])
        let format = try #require(object["response_format"] as? [String: Any])
        #expect(format["mime_type"] as? String == "application/json")
        let schema = try #require(format["schema"] as? [String: Any])
        #expect(schema["required"] as? [String] == ["formulas"])
    }

    @Test func theLastWordsOfGeminiCount() {
        let answer = #"""
            {"status":"completed","steps":[{"type":"thought","signature":"x"},{"type":"model_output","content":[{"type":"text","text":" a"},{"type":"text","text":"b "}]}]}
            """#
        #expect(GeminiAssistant.words(in: Data(answer.utf8)) == "ab")
        #expect(GeminiAssistant.words(in: Data("{}".utf8)) == nil)
    }

    @Test func geminiSaysWhatIsWrong() {
        let wrongKey = Data(#"[{"error":{"code":400,"details":[{"reason":"API_KEY_INVALID"}]}}]"#.utf8)
        #expect(GeminiAssistant.problem(400, wrongKey) == .wrongKey)
        #expect(GeminiAssistant.problem(400, Data()) == .badAnswer)
        #expect(GeminiAssistant.problem(429, Data()) == .usedUp)
        #expect(GeminiAssistant.problem(200, Data()) == nil)
    }

    // MARK: Who is asked

    @Test func theOnesWithTheFewestMistakesComeFirst() {
        let all = ReaderSettings.Place.allCases
        #expect(ReaderSettings.Place.automatic.helpers(beside: .texlet) { _ in true } == [.computer, .gemini, .online])
        #expect(ReaderSettings.Place.automatic.helpers(beside: .texlet) { $0 == .online } == [.online])
        // The best reader of the iPad is better than the online reader.
        let beside = ReaderSettings.Place.automatic.helpers(beside: .texteller) { _ in true }
        #expect(beside == (FormulaModel.texteller.isHere ? [.computer, .gemini] : [.computer, .gemini, .online]))
        #expect(ReaderSettings.Place.gemini.helpers(beside: .texteller) { _ in true } == [.gemini])
        #expect(ReaderSettings.Place.gemini.helpers(beside: .texteller) { _ in false }.isEmpty)
        #expect(ReaderSettings.Place.device.helpers(beside: .texlet) { _ in true }.isEmpty)
        // What someone chose in an older version still counts.
        #expect(all.map(\.rawValue) == ["automatic", "computer", "gemini", "online", "device"])
    }

    @Test func theFirstChoiceIsAskedFirst() throws {
        let defaults = try #require(UserDefaults(suiteName: "assistant-order"))
        defaults.removePersistentDomain(forName: "assistant-order")
        #expect(AssistantKind.order(defaults) { _ in true } == [.computer, .gemini])
        defaults.set("gemini", forKey: AssistantKind.key)
        #expect(AssistantKind.order(defaults) { _ in true } == [.gemini, .computer])
        #expect(AssistantKind.order(defaults) { $0 == .computer } == [.computer])
    }

    // MARK: Reading

    /// Two lines that this iPad could not read.
    private func reader(_ place: ReaderSettings.Place, _ ask: @escaping @Sendable (ReaderSettings.Place) throws -> [String]) -> WritingReader {
        var reader = WritingReader(settings: ReaderSettings(place: place, model: .texlet), learned: LearnedSigns(), formulas: KnownFormulas([]), names: [])
        reader.isSetUp = { _ in true }
        reader.ask = { place, _ in try ask(place) }
        return reader
    }

    private var line: ReadLine { ReadLine(strokes: [InkStroke(points: [.zero, CGPoint(x: 40, y: 30)])].compactMap(\.self)) }

    @Test func theNextOneHelpsWhenTheFirstIsNotThere() async throws {
        let reader = reader(.automatic) { place in
            guard place == .gemini else { throw AssistantError.notThere }
            return ["x^2"]
        }
        #expect(try await reader.read(line, as: .formula).signs.tex == "x^2")
    }

    @Test func nobodyElseIsAskedWhenSomeoneChoseOne() async throws {
        let asked = LockIsolated<[ReaderSettings.Place]>([])
        let reader = reader(.computer) { place in
            asked.withValue { $0.append(place) }
            throw AssistantError.notThere
        }
        _ = try? await reader.read(line, as: .formula)
        #expect(asked.value == [.computer])
    }

    @Test(arguments: [("a<b>c", "a<b>c"), ("$$x$$", "x"), (" \\[y\\] ", "y")])
    func aSmallerSignIsNoTag(_ answer: String, _ tex: String) { #expect(OnlineReader.bare(answer) == tex) }

    // MARK: Answers

    @Test func anAnswerBecomesACard() {
        let answer = AnswerText("**So:** $G_t$ grows.\n\n- one\n2. two\n$$\na<b\n$$.")
        #expect(answer.forCard == "So: \\(G_t\\) grows.\n• one\n2. two\n\\[a<b\\]")
        #expect(answer.html == "<p>So: \\(G_t\\) grows.</p><ul><li>one</li></ul><ol><li value=\"2\">two</li></ol><p>\\[a&lt;b\\]</p>")
        #expect(AnswerText("It costs $5 or $6.").forCard == "It costs $5 or $6.")
        #expect(AnswerText("\n---\n").isEmpty)
    }
}

/// The sheet with questions about a piece.
@Suite("Ask about a piece")
@MainActor
struct AskModelTests {
    private struct Someone: Assistant {
        let answers: @Sendable (AssistantQuestion) throws -> String

        func check() async throws {}
        func answer(_ question: AssistantQuestion) async throws -> String { try answers(question) }
        func read(_ pictures: [Data]) async throws -> [String] { [] }
    }

    private func model(
        defaults: UserDefaults? = nil, isSetUp: @escaping () -> Bool = { true }, _ answers: @escaping @Sendable (AssistantQuestion) throws -> String
    ) -> AskModel {
        let model = AskModel(
            piece: Piece(page: 0, rect: CGRect(x: 0, y: 0, width: 100, height: 50)), topic: "Robotics",
            defaults: defaults ?? .standard, order: { isSetUp() ? [.computer] : [] }, find: { _ in (.computer, Someone(answers: answers)) },
            picture: { UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4)) } }
        )
        model.side = .typed
        return model
    }

    @Test func explainAnswersAfterOneTap() async {
        let seen = LockIsolated<[AssistantQuestion]>([])
        let model = model { question in
            seen.withValue { $0.append(question) }
            return "It is $x$."
        }
        #expect(model.isUnused && !model.canAsk && seen.value.isEmpty, "nothing is asked before a tap")
        model.ask(.explain)
        #expect(!model.isUnused)
        await model.finish()
        #expect(model.turns.map(\.answer.forCard) == ["It is \\(x\\)."])
        #expect(seen.value.map(\.kind) == [.explain] && seen.value.first?.pictures.count == 1 && seen.value.first?.topic == "Robotics")
        model.words = " Why? "
        model.ask()
        await model.finish()
        #expect(seen.value.last?.words == "Why?" && seen.value.last?.earlier.map(\.answer) == ["It is $x$."])
        #expect(model.words.isEmpty && model.turns.count == 2)
        #expect(model.html.contains("<p class=\"question\">Why?</p>"))
    }

    @Test func aQuestionThatWasBegunIsKept() {
        let model = model { _ in "Yes" }
        model.words = "  "
        #expect(model.isUnused && !model.canAsk)
        model.words = "Why"
        #expect(!model.isUnused && model.canAsk)
    }

    @Test func aProblemKeepsMyQuestion() async {
        let isThere = LockIsolated(false)
        let model = model { _ in
            guard isThere.value else { throw AssistantError.notThere }
            return "Now"
        }
        model.words = "Why?"
        model.ask()
        await model.finish()
        #expect(model.problem == AssistantError.notThere.localizedDescription && model.words == "Why?" && !model.isWorking)
        isThere.setValue(true)
        model.tryAgain()
        await model.finish()
        #expect(model.problem == nil && model.turns.map(\.question) == ["Why?"] && model.words.isEmpty)
    }

    @Test func aQuestionWaitsUntilSomeoneIsSetUp() async {
        var isSetUp = false
        let model = model(isSetUp: { isSetUp }) { _ in "It is 2." }
        model.ask(.solve)
        #expect(model.needsHelper && model.turns.isEmpty && !model.isWorking && !model.isUnused)
        model.goOn()
        #expect(model.needsHelper && !model.isWorking, "still nobody")
        isSetUp = true
        model.goOn()
        await model.finish()
        #expect(!model.needsHelper && model.turns.map(\.question) == [AskModel.title(of: .solve)])
    }

    @Test func whoeverSetsNobodyUpIsNotAskedLater() {
        var isSetUp = false
        let model = model(isSetUp: { isSetUp }) { _ in "No" }
        model.ask(.solve)
        model.needsHelper = false
        isSetUp = true
        model.goOn()
        #expect(!model.isWorking && model.isUnused)
    }

    @Test func myQuestionsCanBeKept() throws {
        let defaults = try #require(UserDefaults(suiteName: "assistant-kept"))
        defaults.removePersistentDomain(forName: "assistant-kept")
        let first = model(defaults: defaults) { _ in "" }
        first.keep("Give me a joke about it")
        first.keep("Give me a joke about it")
        #expect(!first.canKeep(AskModel.title(of: .explain)) && !first.canKeep(AskModel.ready[0]))
        #expect(model(defaults: defaults) { _ in "" }.kept == ["Give me a joke about it"])
        first.forget("Give me a joke about it")
        #expect(model(defaults: defaults) { _ in "" }.kept.isEmpty)
    }
}
