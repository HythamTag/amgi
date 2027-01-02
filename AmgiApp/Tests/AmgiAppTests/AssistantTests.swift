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
        // NVIDIA has the model, but this account may not ask it.
        let refused = Data(#"{"status":404,"title":"Not Found","detail":"Function 'x': Not found for account 'y'"}"#.utf8)
        #expect(ServiceAssistant.problem(404, refused) == .notAllowed)
        #expect(ServiceAssistant.problem(404, Data("404 page not found".utf8)) == .noModel)
    }

    @Test func promptInstructionsDoNotReplaceAnswerLanguageInstructions() {
        var question = AssistantQuestion(.own, words: "Example?")
        question.userInstructions = "Give one example."
        question.instructions = "Answer in Arabic."
        #expect(AssistantWords.text(of: question).contains("Give one example."))
        #expect(AssistantWords.text(of: question).contains("Answer in Arabic."))
        #expect(ComputerAssistant.words(of: question) == "Example?\n\nGive one example.\n\nAnswer in Arabic.")
    }

    // MARK: Who is asked

    @Test func formulaReadersDefaultToLocalAndOfferOnlySupportedChoices() {
        let all = ReaderSettings.Place.allCases
        #expect(ReaderSettings().place == .device)
        #expect(ReaderSettings.Place.choices == [.device, .automatic, .computer, .gemini])
        #expect(ReaderSettings.Place.automatic.helpers(beside: .texlet) { _ in true } == [.computer, .gemini])
        #expect(ReaderSettings.Place.automatic.helpers(beside: .texlet) { $0 == .online } == [])
        #expect(ReaderSettings.Place.online.helpers(beside: .texlet) { _ in true }.isEmpty)
        #expect(ReaderSettings.Place.gemini.helpers(beside: .texteller) { _ in true } == [.gemini])
        #expect(ReaderSettings.Place.gemini.helpers(beside: .texteller) { _ in false }.isEmpty)
        #expect(ReaderSettings.Place.device.helpers(beside: .texlet) { _ in true }.isEmpty)
        // Retain the old enum case only so saved values can migrate.
        #expect(all.map(\.rawValue) == ["automatic", "computer", "gemini", "online", "device"])
    }

    @Test func theFirstChoiceIsAskedFirst() throws {
        let defaults = try #require(UserDefaults(suiteName: "assistant-order"))
        defaults.removePersistentDomain(forName: "assistant-order")
        #expect(AssistantKind.order(defaults) { _ in true } == [.computer, .gemini, .groq, .openRouter, .nvidia, .own])
        defaults.set("gemini", forKey: AssistantKind.key)
        #expect(AssistantKind.order(defaults) { _ in true } == [.gemini, .computer, .groq, .openRouter, .nvidia, .own])
        #expect(AssistantKind.order(defaults) { $0 == .computer } == [.computer])
    }

    /// Somebody who has something left, or not.
    private struct Someone: Assistant {
        let name: String
        let problem: AssistantError?

        func check() async throws { if problem == .notThere { throw AssistantError.notThere } }
        func answer(_ question: AssistantQuestion) async throws -> AssistantAnswer {
            if let problem { throw problem }
            return AssistantAnswer(text: "Yes", who: name)
        }
        func read(_ pictures: [Data]) async throws -> [String] { [] }
    }

    @Test func theNextOneAnswersWhenNothingIsLeft() async throws {
        defer { AssistantKind.allCases.forEach(AssistantDesk.forget) }
        let problems = LockIsolated<[AssistantKind: AssistantError]>([.computer: .notThere, .gemini: .usedUp])
        let asked = LockIsolated<[AssistantKind]>([])
        let make: AssistantDesk.Maker = { kind in
            asked.withValue { $0.append(kind) }
            return Someone(name: kind.rawValue, problem: problems.value[kind])
        }
        let question = AssistantQuestion(.explain)
        #expect(try await AssistantDesk.answer(question, by: [.computer, .gemini, .groq], make: make).who == "groq")
        #expect(asked.value == [.computer, .gemini, .groq])
        // The one with nothing left is asked last for a while.
        asked.setValue([])
        #expect(try await AssistantDesk.answer(question, by: [.gemini, .groq], make: make).who == "groq")
        #expect(asked.value == [.groq])
        // What is wrong with the first one says the most.
        problems.setValue([.groq: .away, .own: .usedUp])
        await #expect(throws: AssistantError.away) { try await AssistantDesk.answer(question, by: [.groq, .own], make: make) }
        await #expect(throws: AssistantError.notSetUp) { try await AssistantDesk.answer(question, by: [], make: make) }
    }

    // MARK: Services with a key

    private func body(_ kind: AssistantKind) throws -> [String: Any] {
        var link = ServiceLink(kind, key: "k")
        if kind == .own { link.model = "mine" }
        let question = AssistantQuestion(.own, words: "Why?", pictures: [Data([1, 2])], topic: "Robotics")
        let data = try ServiceAssistant(kind: kind, link: link).body(for: question)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func mostServicesGetAChat() throws {
        let object = try body(.own)
        #expect(object["model"] as? String == "mine")
        let messages = try #require(object["messages"] as? [[String: Any]])
        #expect(messages.map { $0["role"] as? String } == ["system", "user"])
        let parts = try #require(messages.last?["content"] as? [[String: Any]])
        #expect(parts.map { $0["type"] as? String } == ["text", "image_url"])
        #expect((parts.first?["text"] as? String)?.hasPrefix("Why?") == true)
        #expect((parts.last?["image_url"] as? [String: String]) == ["url": "data:image/png;base64,AQI="])
    }

    @Test func openRouterIsToldToAskNobodyWhoKeepsIt() throws {
        let object = try body(.openRouter)
        #expect(object["model"] as? String == "openrouter/free")
        #expect((object["provider"] as? [String: String]) == ["data_collection": "deny"])
        let parts = try #require((object["input"] as? [[String: Any]])?.first?["content"] as? [[String: String]])
        #expect(parts.map { $0["type"] } == ["input_text", "input_image"] && parts.last?["image_url"] == "data:image/png;base64,AQI=")
    }

    @Test func onlyTheAnswerOfAServiceCounts() {
        func words(_ text: String) -> String? { ServiceAssistant.words(in: Data(text.utf8)) }
        #expect(words(#"{"choices":[{"message":{"role":"assistant","content":"<think>\nHm.\n</think>\n\nIt is 2."}}]}"#) == "It is 2.")
        let both = #"{"output":[{"type":"reasoning","summary":[]},{"type":"message","content":[{"type":"output_text","text":"It is 3."}]}]}"#
        #expect(words(both) == "It is 3.")
        #expect(words("{}") == nil && words("no") == nil)
        #expect([200, 401, 402, 429, 404, 502, 400].map { ServiceAssistant.problem($0) } == [nil, .wrongKey, .usedUp, .usedUp, .noModel, .away, .badAnswer])
        #expect([410, 503].map { ServiceAssistant.problem($0) } == [.noModel, .busy])
    }

    /// A service that says what it was told to, one after the other.
    private final class PretendService: URLProtocol {
        static let answers = LockIsolated<[(status: Int, words: String)]>([])

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}

        override func startLoading() {
            let next = Self.answers.withValue { $0.isEmpty ? (status: 500, words: "") : $0.removeFirst() }
            guard let url = request.url, let head = HTTPURLResponse(url: url, statusCode: next.status, httpVersion: nil, headerFields: nil) else { return }
            client?.urlProtocol(self, didReceive: head, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"choices":[{"message":{"content":"\#(next.words)"}}]}"#.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    @Test func tryItAsksARealQuestion() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PretendService.self]
        var link = ServiceLink(.own, key: "k")
        link.address = "https://service.invalid/v1"
        link.model = "mine"
        let service = ServiceAssistant(kind: .own, link: link, session: URLSession(configuration: configuration), pause: .zero)
        let picture = try #require(UIImage(data: ServiceAssistant.seven))
        #expect(picture.size.width == 64 && picture.size.height == 64)

        PretendService.answers.setValue([(200, "It is 7.")])
        try await service.tryOut()
        PretendService.answers.setValue([(200, "I see no picture.")])
        await #expect(throws: AssistantError.cannotSee) { try await service.tryOut() }
        PretendService.answers.setValue([(404, "")])
        #expect(await problem(of: service) == .noModel)
        // Too many people at once: it is asked once more, and not for ever.
        PretendService.answers.setValue([(503, ""), (200, "7")])
        try await service.tryOut()
        PretendService.answers.setValue([(503, ""), (503, ""), (200, "7")])
        #expect(await problem(of: service) == .busy)
        #expect(PretendService.answers.value.count == 1)
    }

    private func problem(of service: ServiceAssistant) async -> AssistantError? {
        do {
            try await service.tryOut()
            return nil
        } catch {
            return AssistantError.of(error)
        }
    }

    /// NVIDIA closes some models for some keys, so the next one is asked, and
    /// the one that answered is asked first from then on.
    @Test func nvidiaFindsAModelThatAnswers() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PretendService.self]
        let link = ServiceLink(.nvidia, key: "k"), kept = LockIsolated<[String]>([])
        #expect(link.isNVIDIA && link.address == "https://integrate.api.nvidia.com/v1" && link.model == ServiceLink.nvidiaModels.first)
        let service = ServiceAssistant(kind: .nvidia, link: link, session: URLSession(configuration: configuration), pause: .zero) { new in
            kept.withValue { $0.append(new.model) }
        }
        PretendService.answers.setValue([(404, ""), (200, "7")])
        try await service.tryOut()
        #expect(kept.value == [ServiceLink.nvidiaModels[1]])
        // Too many people are there: another one helps, and nothing is changed.
        PretendService.answers.setValue([(503, ""), (503, ""), (200, "7")])
        try await service.tryOut()
        #expect(kept.value.count == 1)
        // The key is wrong for all of them.
        PretendService.answers.setValue([(403, ""), (200, "7")])
        #expect(await problem(of: service) == .wrongKey)
        #expect(PretendService.answers.value.count == 1)
        // It checks no pictures at all: nobody waits for the other models.
        PretendService.answers.setValue([(503, "content safety screening is temporarily unavailable"), (200, "7")])
        #expect(await problem(of: service) == .checkDown)
        #expect(PretendService.answers.value.count == 1)
        PretendService.answers.setValue(ServiceLink.nvidiaModels.map { _ in (404, "") })
        #expect(await problem(of: service) == .noModel)
    }

    /// Its thoughts count too, and without this it stops in the middle.
    @Test func nvidiaHasRoomToThink() throws {
        let object = try body(.nvidia)
        #expect(object["max_tokens"] as? Int == 16384 && object["model"] as? String == ServiceLink.nvidiaModels.first)
        #expect(try body(.own)["max_tokens"] == nil)
    }

    @Test func aRefusalSaysItWordForWordAndNeverTheKey() throws {
        let url = try #require(URL(string: "https://x.org/v1/chat/completions"))
        let words = ServiceAssistant.details(404, Data("404 page\n not found for secret-1".utf8), from: url, key: "secret-1")
        #expect(words == "404, x.org/v1/chat/completions: 404 page not found for …")
        #expect(ServiceAssistant.details(500, Data(), from: url, key: "").hasSuffix(": –"))
    }

    @Test(arguments: ["nvidia/nemotron-3.5-vl", " nvidia/nemotron-3.5-vl\n", "nvidia/nemotron\u{2013}3.5\u{2011}vl\u{200B}", "nvidia/ nemotron-3.5-vl\u{FEFF}"])
    func theNameOfAModelIsTidied(_ typed: String) { #expect(ServiceLink.tidiedModel(typed) == "nvidia/nemotron-3.5-vl") }

    @Test(arguments: [
        ("https://api.x.org/v1/", "https://api.x.org/v1"), (" api.x.org/v1/chat/completions ", "https://api.x.org/v1"),
        ("http://192.168.0.7:1234/v1", "http://192.168.0.7:1234/v1"), ("http://mac.local:11434/v1", "http://mac.local:11434/v1"),
        // The key would go over the internet unlocked.
        ("http://api.x.org/v1", nil), ("http://192.168.0.7.evil.org/v1", nil), ("https://me@x.org", nil), ("https://x.org/v1?key=1", nil), ("", nil),
    ])
    func anAddressIsTidied(_ typed: String, _ address: String?) { #expect(ServiceLink.tidied(typed) == address) }

    // MARK: Reading

    /// Two lines that this iPad could not read.
    private func reader(_ place: ReaderSettings.Place, _ ask: @escaping @Sendable (ReaderSettings.Place) throws -> [String]) -> WritingReader {
        var reader = WritingReader(settings: ReaderSettings(place: place, model: .texlet), learned: LearnedSigns(), formulas: KnownFormulas([]), names: [])
        reader.isSetUp = { _ in true }
        reader.readLocally = { _, _, _ in [] }
        reader.ask = { place, _ in try ask(place) }
        return reader
    }

    private var line: ReadLine { ReadLine(strokes: [InkStroke(points: [.zero, CGPoint(x: 40, y: 30)])].compactMap(\.self)) }

    @Test func oneUnreadableFormulaDoesNotDiscardTheNextLine() async throws {
        var reader = reader(.device) { _ in [] }
        reader.readLocally = { _, strokes, _ in
            guard !strokes.isEmpty else { throw ReadingError.badAnswer }
            return [ReadSign("x", sureness: 0.95)]
        }
        let lines = [ReadLine(strokes: [], kind: .formula), ReadLine(strokes: line.strokes, kind: .formula)]
        var preview: Reading?
        try await reader.readFormulas(in: lines) { preview = $0 }
        let result = try #require(preview)
        #expect(result.lines[0].isEmpty)
        #expect(result.lines[1].signs.tex == "x")
        #expect(result.problem != nil)
    }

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

    @Test func confidentLocalFormulaDoesNotGoOnlineByDefault() async throws {
        let asked = LockIsolated<[ReaderSettings.Place]>([])
        var reader = reader(.automatic) { place in
            asked.withValue { $0.append(place) }
            return ["x^2"]
        }
        reader.readLocally = { _, _, _ in [ReadSign("x", sureness: 0.95)] }
        let result = try await reader.read(ReadLine(strokes: [], kind: .formula), as: .formula)
        #expect(result.signs.tex == "x")
        #expect(asked.value.isEmpty)
    }

    @Test func unusableFirstHelperFallsThroughToTheNext() async throws {
        let asked = LockIsolated<[ReaderSettings.Place]>([])
        var reader = WritingReader(
            settings: ReaderSettings(place: .automatic, model: .texlet, checking: .always),
            learned: LearnedSigns(), formulas: KnownFormulas([]), names: []
        )
        reader.isSetUp = { _ in true }
        reader.readLocally = { _, _, _ in [ReadSign("x")] }
        reader.ask = { place, _ in
            asked.withValue { $0.append(place) }
            return place == .computer ? [""] : ["x^2"]
        }
        let result = try await reader.read(ReadLine(strokes: [], kind: .formula), as: .formula)
        #expect(asked.value == [.computer, .gemini])
        #expect(result.signs.tex == "x^2")
    }

    /// "x + 1 = 7", and somebody answers with something else.
    @Test func anAnswerThatMissesHalfOfTheInkDoesNotCount() {
        let ink: [[(Double, Double)]] = [
            [(0, 0), (30, 40)], [(30, 0), (0, 40)], [(60, 20), (90, 20)], [(75, 5), (75, 35)], [(120, 0), (120, 40)],
            [(150, 14), (180, 14)], [(150, 27), (180, 27)], [(210, 0), (235, 0), (215, 40)],
        ]
        var line = ReadLine(strokes: ink.compactMap { InkStroke(points: $0.map { CGPoint(x: $0.0, y: $0.1) }) }, kind: .formula)
        let other = ["G", "_", "{", "t", "}"].map { ReadSign($0) }, right = ["x", "+", "1", "=", "7"].map { ReadSign($0) }
        #expect(!WritingReader.isWorse(other, than: line), "Without an own reading every answer helps")
        line.signs = right
        #expect(!line.missesInk && WritingReader.isWorse(other, than: line) && !WritingReader.isWorse(right, than: line))
        // Neither of them fits, so the better reader decides.
        line.signs = other
        #expect(!WritingReader.isWorse(other, than: line))
    }

    @Test(arguments: [("a<b>c", "a<b>c"), ("$$x$$", "x"), (" \\[y\\] ", "y")])
    func aSmallerSignIsNoTag(_ answer: String, _ tex: String) { #expect(OnlineReader.bare(answer) == tex) }

    // MARK: Answers

    @Test func anAnswerBecomesACard() {
        let answer = AnswerText("**So:** $G_t$ grows.\n\n- one\n2. two\n$$\na<b\n$$.")
        #expect(answer.forCard == "So: \\(G_t\\) grows.\n• one\n2. two\n\\[a<b\\]")
        #expect(answer.html == "<p dir=\"auto\"><strong>So:</strong> \\(G_t\\) grows.</p><ul><li dir=\"auto\">one</li></ul><ol><li dir=\"auto\" value=\"2\">two</li></ol><p dir=\"auto\">\\[a&lt;b\\]</p>")
        #expect(AnswerText("It costs $5 or $6.").forCard == "It costs $5 or $6.")
        #expect(AnswerText("\n---\n").isEmpty)
    }

    @Test func richAnswersKeepTablesAndSafeSVG() {
        let table = AnswerText("| Name | Empty | Value |\n| --- | --- | --- |\n| Alpha | | One |\n| Beta | Two | Three |")
        #expect(table.html.contains("<table dir=\"auto\">"))
        #expect(table.html.contains("<th dir=\"auto\">Name</th>"))
        #expect(table.html.contains("<td dir=\"auto\"></td>"))
        let arabic = AnswerText("المعادلة\n| المثال | القيمة |\n| --- | --- |\n| السرعة | $v=|x|$ |")
        #expect(arabic.html.contains("<p dir=\"auto\">المعادلة</p>"))
        #expect(arabic.html.contains("<td dir=\"auto\">\\(v=|x|\\)</td>"))
        let diagram = AnswerText("<svg viewBox=\"0 0 10 10\">\n<circle cx=\"5\" cy=\"5\" r=\"4\" />\n</svg>")
        #expect(diagram.html.contains("<circle"))
        #expect(diagram.html.contains("</svg>"))
        let colored = AnswerText(#"Keep <span style="color:#ff8800">this</span> visible."#)
        #expect(colored.html.contains(#"<span style="color:#ff8800">this</span>"#))
        let svg = AnswerText(#"<svg viewBox="0 0 10 10"><circle cx="5" cy="5" r="4" /></svg>"#)
        #expect(svg.html.contains("<svg"))
        #expect(svg.html.contains("<circle"))
        let unsafe = AnswerText(#"<svg onload="alert(1)"><script>alert(1)</script><foreignObject><p>unsafe</p></foreignObject><image href="https://example.com/image.svg"/><circle r="4" /></svg>"#)
        #expect(!unsafe.html.contains("onload"))
        #expect(!unsafe.html.contains("<script"))
        #expect(!unsafe.html.contains("https://"))
        #expect(unsafe.html.contains("<circle"))
    }

    @MainActor
    @Test func commonMarkdownRendersAndConvertsForAPage() async throws {
        let answer = AnswerText("""
            # Heading

            **Bold** and *italic*, `code`, [link](https://example.com/?a=1&b=2).

            - parent
              - child

            > quote
            >> nested

            ```swift
            let value = "$x$ <tag>"
            left | right
            --- | ---
            ```
            """)
        #expect(answer.html.contains("<h1 dir=\"auto\">Heading</h1>"))
        #expect(answer.html.contains("<strong>Bold</strong>"))
        #expect(answer.html.contains("<em>italic</em>"))
        #expect(answer.html.contains("<code>code</code>"))
        #expect(AnswerText("Keep `$x$ *y*` plain").html.contains("<code>$x$ *y*</code> plain"))
        #expect(AnswerText("**One** then **two**").html.contains("<strong>One</strong> then <strong>two</strong>"))
        #expect(answer.html.contains(#"href="https://example.com/?a=1&amp;b=2""#))
        #expect(answer.html.contains("<ul><li dir=\"auto\">parent<ul><li dir=\"auto\">child</li></ul></li></ul>"))
        #expect(answer.html.contains("<blockquote><p dir=\"auto\">quote</p><blockquote><p dir=\"auto\">nested</p></blockquote></blockquote>"))
        #expect(answer.html.contains(#"<pre><code>let value = "$x$ &lt;tag&gt;"#))
        #expect(answer.html.contains("left | right\n--- | ---\n</code></pre>"))
        #expect(!AnswerText("[unsafe](javascript:alert(1))").html.contains("href=\"javascript:"))
        #expect(AnswerText("**unfinished `code").html.contains("**unfinished `code"))
        #expect(answer.forCard.contains(">> nested"))

        let folder = WritingFolder(url: .temporaryDirectory.appending(path: "AnswerText-\(UUID().uuidString)", directoryHint: .isDirectory))
        let typed = try await TypedText(answer, pictures: FormulaPage(), folder: folder)
        #expect(typed.lines.map(\.style.rawValue) == ["heading", "text", "bullet", "bullet", "quote", "quote", "code", "code", "code"])
        #expect(typed.html.contains("left | right\n--- | ---\n</code></pre>"))
        #expect(typed.lines[2].depth == 0 && typed.lines[3].depth == 1)
        #expect(typed.lines[4].depth == 1 && typed.lines[5].depth == 2)
        #expect(typed.lines[1].parts.contains { $0.text == "Bold" && $0.isBold })
        #expect(typed.lines[1].parts.contains { $0.text == "code" && $0.isCode })
        #expect(typed.lines[1].parts.contains { $0.link == "https://example.com/?a=1&b=2" })
        #expect(typed.html.contains("<blockquote><p>quote</p><blockquote><p>nested</p></blockquote></blockquote>"))
    }

    @MainActor
    @Test func pastedMarkdownGetsItsLookAndKeepsPlainText() async {
        #expect(MarkdownText.isRich("**bold** and $x$"))
        #expect(MarkdownText.isRich("# Heading\n\n- one"))
        #expect(!MarkdownText.isRich("plain words\n\nwith empty lines"))
        #expect(!MarkdownText.isRich("  indented plain words"))
        #expect(!MarkdownText.isRich("It costs $5 or $6."))
        #expect(!MarkdownText.isRich("snake_case_name"))
        #expect(!MarkdownText.isRich("2*3*4 and x**2"))
        #expect(AnswerText("snake_case_name").forCard == "snake_case_name")
        #expect(AnswerText("2*3*4 and x**2").forCard == "2*3*4 and x**2")
        #expect(AnswerText("_italic_").forCard == "italic")
        #expect(AnswerText("**bold**thing").forCard == "boldthing")

        let plain = await MarkdownText.typed("plain\n\nwords", pictures: nil, folder: nil)
        #expect(plain.lines.count == 3 && plain.lines[1].parts.isEmpty && plain.plain == "plain\n\nwords")
        let indented = await MarkdownText.typed("  indented\n    more", pictures: nil, folder: nil)
        #expect(indented.plain == "  indented\n    more")

        let rich = await MarkdownText.typed(
            "# Heading\n\n- **one**\n- *two* with `code` and [link](https://example.com/?a=1&b=2)\n\n$$\nx^2\n$$",
            pictures: nil, folder: nil
        )
        #expect(rich.lines.map(\.style.rawValue) == ["heading", "text", "bullet", "bullet", "text", "text"])
        #expect(rich.lines[0].parts.map(\.text) == ["Heading"])
        #expect(rich.lines[1].parts.isEmpty && rich.lines[4].parts.isEmpty)
        #expect(rich.lines[2].parts.contains { $0.text == "one" && $0.isBold })
        #expect(rich.lines[3].parts.contains { $0.text == "two" && $0.isItalic })
        #expect(rich.lines[3].parts.contains { $0.text == "code" && $0.isCode })
        #expect(rich.lines[3].parts.contains { $0.text == "link" && $0.link == "https://example.com/?a=1&b=2" })
        // Without a page to draw with, the formula's TeX stays readable.
        #expect(rich.lines[5].parts.map(\.text) == ["\\[x^2\\]"])

        let spaced = await MarkdownText.typed("# Heading\n\nFirst **bold**.\n\n\nSecond.", pictures: nil, folder: nil)
        #expect(spaced.lines.map(\.style.rawValue) == ["heading", "text", "text", "text", "text"])
        #expect(spaced.lines[1].parts.isEmpty && spaced.lines[3].parts.isEmpty)
        let trimmed = await MarkdownText.typed("\n\n- one\n\n", pictures: nil, folder: nil)
        #expect(trimmed.lines.map(\.style.rawValue) == ["bullet"])
        let windows = await MarkdownText.typed("plain\r\nlines", pictures: nil, folder: nil)
        #expect(windows.lines.count == 2 && windows.plain == "plain\nlines")
    }

    @MainActor
    @Test func markdownTablesRenderAsAlignedRows() async {
        let source = "| Name | Empty | Value |\n| --- | --- | --- |\n| Alpha | | One |\n| Beta | Two | Three |"
        #expect(MarkdownText.isRich(source))
        let table = await MarkdownText.typed(source, pictures: nil, folder: nil)
        #expect(table.lines.map(\.style.rawValue) == ["code", "code", "code", "code"])
        #expect(table.lines.map { $0.parts.first?.text ?? "" } == [
            "Name  | Empty | Value", "------+-------+------", "Alpha |       | One  ", "Beta  | Two   | Three",
        ])
        #expect(table.lines[0].parts.first?.isBold == true)

        // Short GFM dividers, escaped pipes, and math inside table cells render cleanly.
        let mathSource = "| Property | Sampled Q-value | True Q-value |\n|-|-|-|\n| Notation | $\\hat{Q}_t$ | $Q^\\pi(s_t, a_t)$ |\n| Pipe | a\\|b | $\\frac{1}{3}$ |"
        let mathAnswer = MarkdownText.parse(mathSource)
        #expect(MarkdownText.isRich(mathAnswer))
        #expect(!MarkdownText.hasFormula(mathAnswer))
        let mathTable = await MarkdownText.typed(mathAnswer, pictures: nil, folder: nil)
        let joinedMath = mathTable.plain
        #expect(joinedMath.contains("Q\u{0302}_t") && joinedMath.contains("Q^π(s_t,a_t)"))
        #expect(joinedMath.contains("a|b") && joinedMath.contains("1/3"))

        // Long cells wrap inside their columns without dropping or repeating other columns.
        let long = await MarkdownText.typed(
            "| Property | Sampled Q | True Q |\n| --- | --- | --- |\n| Future trajectories | One | Expectation over all future paths |",
            pictures: nil, folder: nil
        )
        #expect(long.lines.count > 4 && long.lines.allSatisfy { $0.style == .code })
        let rowsText = long.lines.dropFirst(2).map { $0.parts.first?.text ?? "" }.joined(separator: "\n")
        #expect(rowsText.contains("Future") && rowsText.contains("trajectories"))
        #expect(rowsText.contains("One") && rowsText.contains("Expectation") && rowsText.contains("paths"))
        // "Future" must not repeat on wrapped continuation lines of the same row.
        let futureOccurrences = long.lines.dropFirst(2).filter { ($0.parts.first?.text ?? "").contains("Future") }.count
        #expect(futureOccurrences == 1)
    }

    @Test func editingTypedTextKeepsCodeAndLinkBoundaries() {
        var line = TypedText.Line(parts: [
            .init(text: "plain "),
            .init(text: "code", isCode: true),
            .init(text: " link", link: "https://example.com"),
        ])
        line.join()
        #expect(line.parts.count == 3)
        #expect(line.parts[1].isCode && line.parts[2].link == "https://example.com")
    }
}

/// The sheet with questions about a piece.
@Suite("Ask about a piece")
@MainActor
struct AskModelTests {
    private func model(
        defaults: UserDefaults? = nil, promptLibrary: AskPromptLibrary? = nil, isSetUp: @escaping () -> Bool = { true },
        _ answers: @escaping @Sendable (AssistantQuestion) throws -> String
    ) -> AskModel {
        let defaults = defaults ?? .standard
        let model = AskModel(
            piece: Piece(page: 0, rect: CGRect(x: 0, y: 0, width: 100, height: 50)), topic: "Robotics",
            defaults: defaults, promptLibrary: promptLibrary ?? AskPromptLibrary(defaults: defaults), order: { isSetUp() ? [.computer] : [] },
            reply: { question, _ in AssistantAnswer(text: try answers(question), who: "Claude") },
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
        #expect(model.turns.first?.cardQuestion == nil && model.selectedTurnID == model.turns.first?.id)
        model.words = " Why? "
        model.ask()
        await model.finish()
        #expect(seen.value.last?.words == "Why?" && seen.value.last?.earlier.map(\.answer) == ["It is $x$."])
        #expect(model.turns.last?.cardQuestion == "Why?")
        #expect(model.words.isEmpty && model.turns.count == 2)
        #expect(model.html.contains("<p class=\"question\" dir=\"auto\">Why?</p>"))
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

    /// Without anybody set up, a chat outside of the app can answer.
    @Test func aChatAnswersOverTheClipboard() async throws {
        let model = model(isSetUp: { false }) { _ in "No" }
        #expect(!model.canHandOver)
        model.ask(.explain)
        #expect(model.needsHelper && model.canHandOver)
        let picture = try #require(await model.handOver(to: .chatGPT).flatMap(UIImage.init))
        #expect(picture.size.width == 1100 && picture.size.height > 100)
        #expect(model.handed?.chat == .chatGPT && !model.needsHelper && !model.isUnused)
        model.bring("  \n")
        #expect(model.turns.isEmpty && model.problem != nil && model.handed != nil, "it can be copied once more")
        model.bring("### So\nIt is \\(x\\).")
        #expect(model.handed == nil && model.turns.map(\.who) == ["ChatGPT"])
        #expect(model.turns.first?.answer.forCard == "So\nIt is \\(x\\)." && model.turns.first?.question == AskModel.title(of: .explain))
        model.bring("Once more")
        #expect(model.turns.count == 1)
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

    @Test func savedQuestionsMigrateToThePromptLibrary() throws {
        let defaults = try #require(UserDefaults(suiteName: "assistant-prompts"))
        defaults.removePersistentDomain(forName: "assistant-prompts")
        defaults.set(["Give me a joke about it"], forKey: AskPromptLibrary.legacyKey)
        let library = AskPromptLibrary(defaults: defaults)
        let migrated = try #require(library.prompts.first { $0.name == "Give me a joke about it" })
        #expect(migrated.instructions == "Give me a joke about it" && !migrated.isStarter)
        #expect(defaults.object(forKey: AskPromptLibrary.legacyKey) == nil)
        #expect(AskPromptLibrary(defaults: defaults).prompts.contains(migrated))
    }

    @Test func unreadablePromptsKeepTheSavedDataAndLegacyQuestions() throws {
        let defaults = try #require(UserDefaults(suiteName: "assistant-prompts-unreadable"))
        defaults.removePersistentDomain(forName: "assistant-prompts-unreadable")
        let unreadable = Data("{".utf8)
        defaults.set(unreadable, forKey: AskPromptLibrary.key)
        defaults.set(["Legacy question"], forKey: AskPromptLibrary.legacyKey)

        let library = AskPromptLibrary(defaults: defaults)
        let legacy = try #require(library.prompts.first { $0.name == "Legacy question" })
        #expect(library.needsRestore && library.problem != nil)
        #expect(defaults.data(forKey: AskPromptLibrary.key) == unreadable)
        library.save(AskPromptLibrary.Prompt(id: "new", name: "New", instructions: "New instructions"))
        #expect(!library.prompts.contains { $0.id == "new" })

        library.restoreStarterPrompts()
        #expect(!library.needsRestore && library.problem == nil && library.prompts.contains(legacy))
        #expect(defaults.object(forKey: AskPromptLibrary.legacyKey) == nil)
    }

    @Test func restoringStarterPromptsKeepsCustomPrompts() throws {
        let defaults = try #require(UserDefaults(suiteName: "assistant-prompts-restore"))
        defaults.removePersistentDomain(forName: "assistant-prompts-restore")
        let library = AskPromptLibrary(defaults: defaults)
        let custom = AskPromptLibrary.Prompt(id: "custom", name: "My prompt", instructions: "Use my notes")
        library.save(custom)
        library.delete(try #require(library.prompts.first { $0.id == "example" }))
        library.restoreStarterPrompts()
        #expect(library.prompts.contains(custom))
        #expect(library.prompts.contains { $0.id == "example" })
        #expect(AskPromptLibrary(defaults: defaults).prompts.contains(custom))
    }

    @Test func savingACustomPromptKeepsItsInstructions() async throws {
        let defaults = try #require(UserDefaults(suiteName: "assistant-prompts-copy"))
        defaults.removePersistentDomain(forName: "assistant-prompts-copy")
        let library = AskPromptLibrary(defaults: defaults)
        let prompt = AskPromptLibrary.Prompt(id: "custom", name: "Examples", instructions: "Give two examples.")
        library.save(prompt)
        let model = model(defaults: defaults, promptLibrary: library) { _ in "Answer" }
        model.ask(prompt, replyingTo: nil)
        await model.finish()

        model.saveQuestionAsPrompt(try #require(model.turns.first))
        let copy = try #require(library.prompts.last)
        #expect(copy.id != prompt.id && copy.name == prompt.name && copy.instructions == prompt.instructions && !copy.isStarter)
    }

    @Test func aPromptTargetsTheSelectedReplyEvenWhenItIsOlder() async throws {
        let seen = LockIsolated<[AssistantQuestion]>([])
        let model = model { question in
            seen.withValue { $0.append(question) }
            return "Answer"
        }
        model.ask(.explain)
        await model.finish()
        let firstID = try #require(model.turns.first?.id)
        model.ask(.solve)
        await model.finish()
        model.selectTurn(firstID)
        let prompt = AskPromptLibrary.Prompt(id: "example", name: "Example", instructions: "Give one example", isStarter: true)
        model.answersInArabic = true
        model.ask(prompt, replyingTo: firstID)
        await model.finish()
        #expect(seen.value.last?.userInstructions == "Give one example")
        #expect(seen.value.last?.instructions == "Answer in Arabic. Keep equations and their variables as written.")
        #expect(seen.value.last?.earlier.last?.answer == "Answer")
        #expect(model.turns.last?.source == .prompt(id: "example", isStarter: true))
        #expect(model.selectedTurnID == model.turns.last?.id)
    }

    @Test func typedFollowUpUsesAnOlderAnswerAndPreservesANewerSelection() async throws {
        let seen = LockIsolated<[AssistantQuestion]>([])
        let model = model { question in
            seen.withValue { $0.append(question) }
            return "Answer to \(question.words)"
        }
        for number in 1...8 {
            model.words = "Question \(number)"
            model.ask()
            await model.finish()
        }
        let second = model.turns[1], third = model.turns[2]
        model.selectTurn(second.id)
        model.words = "Go on"
        model.ask()
        model.selectTurn(third.id)
        await model.finish()
        #expect(seen.value.last?.earlier.last?.answer == second.words)
        #expect(model.hasReplyTarget && model.selectedTurnID == third.id)
        #expect(model.html.contains("data-turn=\"\(third.id.uuidString)\" id=\"answer\""))
        #expect(model.html.components(separatedBy: "data-action=\"page\"").count == model.turns.count + 1)
        model.followLatest()
        #expect(!model.hasReplyTarget && model.selectedTurnID == model.turns.last?.id)
    }

    @Test func searchCanRunTheFifthPromptWithoutReordering() async throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let library = AskPromptLibrary(defaults: defaults)
        library.saveQuestionAsPrompt("Draw", instructions: "Sketch the derivative")
        let prompt = try #require(library.matching("DERIVATIVE").first)
        #expect(library.prompts[4] == prompt)
        let model = model(defaults: defaults, promptLibrary: library) { $0.userInstructions }
        model.ask(prompt, replyingTo: nil)
        await model.finish()
        #expect(model.turns.last?.words == "Sketch the derivative")
    }

    @Test func externalPromptHandoverKeepsOnlyItsTargetReply() async throws {
        let model = model { _ in "Answer" }
        model.ask(.explain)
        await model.finish()
        let targetID = try #require(model.turns.first?.id)
        model.ask(.solve)
        await model.finish()

        var question = AssistantQuestion(.own, words: "Give an example", earlier: [
            AssistantQuestion.Turn(question: "unrelated", answer: "unrelated answer")
        ])
        question.userInstructions = "Use the selected reply."
        let handed = model.questionForChat(question, replyingTo: targetID)
        #expect(handed.earlier == [AssistantQuestion.Turn(question: AskModel.title(of: .explain), answer: "Answer")])
        #expect(handed.userInstructions == "Use the selected reply.")
        let text = ChatApp.words(of: handed)
        #expect(text.contains("Earlier they asked: \(AskModel.title(of: .explain))\nYou answered: Answer"))
        #expect(text.contains("Give an example") && !text.contains("unrelated"))
        #expect(model.questionForChat(question, replyingTo: nil).earlier.isEmpty)
    }
}
