import AmgiCardWeb
import CoreGraphics
import Foundation
import PDFKit
import Testing
import UIKit
@testable import Handwriting

/// Handwriting on its way to words and formulas.
@Suite("Handwriting")
struct HandwritingTests {
    // MARK: Signs

    @Test(arguments: [
        #"\frac{a}{b}"#, #"\mathbb{E}_{\tau\sim p_\theta}[R(\tau)]"#, #"\int p\,dx"#, #"\begin{matrix}a&b\\c&d\end{matrix}"#, #"\text{if }x"#, #"\left\{x\right."#,
    ])
    func aFormulaIsTheSameAfterItWasTakenApart(_ tex: String) {
        let once = TeXSigns.joined(TeXSigns.split(tex))
        #expect(TeXSigns.split(once) == TeXSigns.split(tex))
    }

    @Test func lettersOfAnotherKindAreOneSign() {
        #expect(TeXSigns.split(#"\mathbb { E } [ x ]"#) == [#"\mathbb{E}"#, "[", "x", "]"])
        let grouped = TeXSigns.grouped([ReadSign(#"\mathbb"#), ReadSign("{"), ReadSign("E", sureness: 0.4, others: ["F"]), ReadSign("}"), ReadSign("x")])
        #expect(grouped.map(\.text) == [#"\mathbb{E}"#, "x"])
        #expect(grouped[0].isUnsure && grouped[0].others == [#"\mathbb{F}"#, "E"])
        // The reader stopped in the middle.
        #expect(TeXSigns.grouped([ReadSign(#"\mathrm"#), ReadSign("{"), ReadSign("l")]).count == 1)
        #expect(TeXSigns.grouped([ReadSign(#"\mathrm"#), ReadSign("{")]).count == 1)
    }

    @Test func whatIsOpenIsClosed() {
        func repaired(_ tex: String) -> String { TeXSigns.repaired(TeXSigns.split(tex).map { ReadSign($0) }).tex }
        for tex in [#"\frac{a}{b"#, "x^{2", "a}b", #"\left(x"#, #"\frac{a}"#] {
            let signs = TeXSigns.split(repaired(tex))
            #expect(signs.count { $0 == "{" } == signs.count { $0 == "}" })
            #expect(signs.count { $0 == #"\left"# } == signs.count { $0 == #"\right"# })
        }
        #expect(repaired(#"\frac{a}{b}+c"#) == #"\frac{a}{b}+c"#)
    }

    @Test func signsHaveNamesThatPeopleKnow() {
        #expect(TeXSigns.shown(#"\rho"#) == "ρ")
        #expect(TeXSigns.shown(#"\mathbb{R}"#) == "ℝ")
        #expect(TeXSigns.shown(#"\mathbb{E}"#) == "𝔼")
        #expect(TeXSigns.shown(#"\mathcal{N}"#) == "𝒩")
        #expect(TeXSigns.shown(#"\log"#) == "log")
        #expect(TeXSigns.shown(#"\operatorname{argmax}"#) == "argmax")
        #expect(TeXSigns.shown("x") == "x")
    }

    @Test func aSignOffersOthersThatLookTheSame() {
        let sign = ReadSign("p", sureness: 0.5, others: ["q"])
        #expect(sign.choices.first == "q" && sign.choices.contains(#"\rho"#) && !sign.choices.contains("p"))
        #expect(!ReadSign("{", sureness: 0.1).isUnsure)
    }

    // MARK: Learning

    @Test func correctionsChangeWhatIsReadNext() throws {
        let folder = URL.temporaryDirectory.appending(path: "HandwritingTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LearnedStore(folder: folder)
        let strokes = try [#require(InkStroke(points: [.zero, CGPoint(x: 10, y: 20)]))]
        for _ in 0..<3 {
            var line = ReadLine(strokes: strokes, kind: .formula, signs: [ReadSign("p"), ReadSign("="), ReadSign("1")])
            line.signs[0] = ReadSign(#"\rho"#)
            try store.learn(from: line)
        }
        #expect(store.signs.sorted.first == LearnedSigns.Fix(read: "p", meant: #"\rho"#, times: 3))
        #expect(store.exampleCount == 3)
        #expect(store.signs.bonus(from: "p", to: #"\rho"#) > 1)
        let next = store.signs.applied(to: [ReadSign("p"), ReadSign("x")])
        #expect(next.map(\.text) == [#"\rho"#, "x"])
        // It says so, so that a wrong guess is easy to see.
        #expect(next[0].isUnsure && next[0].others == ["p"])
        // The next start knows it too.
        #expect(LearnedStore(folder: folder).signs == store.signs)
        try store.forgetAll()
        #expect(store.signs.fixes.isEmpty && store.exampleCount == 0)
    }

    @Test func whatWasLearnedIsNoDoubt() {
        // The first four are not part of a formula.
        let known = ["<s>", "<pad>", "</s>", "<unk>", "v", "V", "x"]
        func read(_ v: Float, _ capital: Float, _ learned: LearnedSigns) -> ReadSign? {
            var decoder = SignDecoder(known: known, learned: learned)
            _ = decoder.add([[0.001, 0.001, 0.001, 0.001, v, capital, 0.01].map { log($0) }])
            return decoder.signs.first
        }
        var learned = LearnedSigns()
        let before = read(0.6, 0.35, learned)
        #expect(before?.text == "v" && before?.isUnsure == true)
        for _ in 0..<5 { learned.note(read: "v", meant: "V") }
        let after = read(0.6, 0.35, learned)
        #expect(after?.text == "V" && after?.isUnsure == false)
        // This one can be either, so it is better to ask.
        #expect(read(0.93, 0.05, learned)?.isUnsure == true)
        // Nothing was corrected here.
        #expect(read(0.01, 0.95, learned)?.isUnsure == false)
    }

    @Test func piecesOfLaTeXBecomeSigns() {
        let pieces = [
            ReadSign("\\[", sureness: 0.99), ReadSign("v", sureness: 0.6, others: ["V", "\\"]), ReadSign("_{"), ReadSign("n"), ReadSign("}="),
            ReadSign(" \\", sureness: 0.9), ReadSign("alpha", sureness: 0.5, others: ["beta", "al", "a"]), ReadSign(" \\"), ReadSign("mathbb"),
            ReadSign("{"), ReadSign("E", sureness: 0.4, others: ["R", "E}"]), ReadSign("}("), ReadSign("st", sureness: 0.3, others: ["sl", "s_"]), ReadSign(")\\]"),
        ]
        let signs = TeXSigns.signs(of: pieces)
        #expect(signs.map(\.text) == ["v", "_", "{", "n", "}", "=", #"\alpha"#, #"\mathbb{E}"#, "(", "s", "t", ")"])
        #expect(signs[0].sureness == 0.6 && signs[0].others == ["V"])
        // A sign is as sure as its least sure piece, and only real signs are offered.
        #expect(signs[6].sureness == 0.5 && signs[6].others == [#"\beta"#])
        #expect(signs[7].sureness == 0.4 && signs[7].others == [#"\mathbb{R}"#])
        #expect(signs[9].others.isEmpty && signs[10].others == ["l"])
        #expect(TeXSigns.signs(of: []).isEmpty)
    }

    @Test func whatWasLearnedCountsForPiecesToo() {
        let known = ["", "", "", "", "", " \\", "alpha", "propto", " v", " V"]
        var learned = LearnedSigns()
        for _ in 0..<5 {
            learned.note(read: #"\alpha"#, meant: #"\propto"#)
            learned.note(read: "v", meant: "V")
        }
        func read(_ learned: LearnedSigns) -> [String] {
            var decoder = SignDecoder(known: known, learned: learned)
            for chances: [Float] in [[0, 0, 0, 0, 0.9, 0.8, 0.1, 0, 0, 0], [0, 0, 0, 0, 0.9, 0, 0.6, 0.4, 0, 0], [0, 0, 0, 0, 0.9, 0, 0, 0, 0.6, 0.3]] {
                _ = decoder.add([chances.map { log($0 + 0.001) }])
            }
            return TeXSigns.signs(of: decoder.signs).map(\.text)
        }
        // An empty piece is never taken, however likely it is.
        #expect(read(LearnedSigns()) == [#"\alpha"#, "v"])
        #expect(read(learned) == [#"\propto"#, "V"])
    }

    @Test func somethingElseTeachesNothing() {
        let changes = LearnedStore.changes(from: ["a", "+", "b"], to: Array("wxyzuvst=9876").map(String.init))
        #expect(changes.fixes.isEmpty && changes.kept.isEmpty)
        let fix = LearnedStore.changes(from: ["v", "=", "2"], to: [#"\nu"#, "=", "2"])
        #expect(fix.fixes.map(\.meant) == [#"\nu"#] && fix.kept == ["=", "2"])
    }

    @Test func formulasToCopyCanBeTakenApart() {
        #expect(TeachFormulas.all.count >= 40)
        for tex in TeachFormulas.all {
            let signs = TeXSigns.split(tex)
            #expect(signs.count { $0 == "{" } == signs.count { $0 == "}" })
            #expect(TeXSigns.repaired(signs.map { ReadSign($0) }).map(\.text) == signs)
        }
    }

    // MARK: Lines

    private static func arc(_ middle: CGPoint, _ width: Double, _ height: Double, from: Double, to: Double) -> [CGPoint] {
        (0...16).map { (step: Int) -> CGPoint in
            let degrees = from + (to - from) * Double(step) / 16
            let angle = degrees * Double.pi / 180
            return CGPoint(x: middle.x + width * cos(angle), y: middle.y + height * sin(angle))
        }
    }

    private static func line(_ numbers: Double...) -> [CGPoint] {
        stride(from: 0, to: numbers.count, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
    }

    /// "a + b = c", as low as `y`.
    private func sum(y: Double = 0) -> [InkStroke] {
        let a = Self.arc(CGPoint(x: 14, y: 46), 13, 14, from: -40, to: -360) + Self.line(28, 32, 28, 60, 32, 60)
        let b = Self.line(100, 6, 100, 60) + Self.arc(CGPoint(x: 112, y: 47), 12, 13, from: 180, to: -180)
        let c = Self.arc(CGPoint(x: 200, y: 46), 13, 14, from: -45, to: -315)
        let plus = [Self.line(50, 42, 80, 42), Self.line(65, 27, 65, 57)], equals = [Self.line(140, 38, 170, 38), Self.line(140, 50, 170, 50)]
        let all: [[CGPoint]] = [a] + plus + [b] + equals + [c]
        return all.compactMap { stroke in InkStroke(points: stroke.map { CGPoint(x: $0.x, y: $0.y + y) }) }
    }

    @Test func linesAreFoundInTheRightOrder() {
        let lines: [[InkStroke]] = InkLines.split(sum(y: 200) + sum())
        #expect(lines.count == 2)
        #expect(lines.allSatisfy { $0.count == sum().count })
        #expect((lines.first?.bounds.minY ?? 0) < 100)
        #expect(InkLines.split([InkStroke]()).isEmpty)
    }

    @Test func wordsAndFormulasAreToldApart() {
        let words: Set<String> = ["the", "gradient", "is", "zero", "where", "at", "goal"]
        func kind(_ text: String) -> LineKind { LineKind.guess(text) { words.contains($0.lowercased()) } }
        #expect(kind("the gradient is zero") == .words)
        #expect(kind("where V = 0 at the goal") == .words)
        #expect(kind("x + 1 = 2") == .formula)
        #expect(kind("log p(x)") == .formula)
        #expect(kind("") == .formula)
    }

    @Test func thePictureHasInkInIt() {
        let picture = InkPicture.square(sum(), line: 4, for: TexletReader.square)
        #expect(picture.width == 384 && picture.height == 384 && picture.pixels.count == 384 * 384)
        let middle = picture.pixels[(192 * 384)..<(193 * 384)]
        #expect(middle.contains { $0 < 0.1 } && middle.contains { $0 > 0.9 })
        // The other reader wants the writing in the corner.
        let corner = InkPicture.square(sum(), line: 5, for: TexTellerReader.square)
        #expect(corner.width == 448 && corner.pixels[0] == 1 && corner.pixels.last == TexTellerReader.square.around)
    }

    // MARK: Online

    @Test(arguments: [("$$x^2$$", "x^2"), (#"\[a+b\]"#, "a+b"), ("<div>$x$</div>", "x"), ("  y ", "y"), ("", "")])
    func theOnlineAnswerIsPlainLaTeX(_ answer: String, _ tex: String) { #expect(OnlineReader.plain(answer) == tex) }

    @Test func thePagesOfAnAnswerStayInOrder() {
        let file = #"""
            {"result":{"layoutParsingResults":[{"markdown":{"text":"$$a$$"}},{"markdown":{"text":""}}]}}
            {"result":{"layoutParsingResults":[{"markdown":{"text":"$$b$$"}}]}}
            """#
        #expect(OnlineReader.pages(in: Data(file.utf8)) == ["a", "", "b"])
        #expect(OnlineReader.pages(in: Data("no".utf8)).isEmpty)
    }

    @Test func onlyThePictureIsSent() throws {
        let form = OnlineForm(fields: [("model", "m")], file: Data("%PDF".utf8), boundary: "X")
        #expect(form.type == "multipart/form-data; boundary=X")
        let body = try #require(String(data: form.body, encoding: .utf8))
        #expect(body.hasPrefix("--X\r\n") && body.hasSuffix("\r\n--X--\r\n"))
        #expect(body.contains("name=\"model\"\r\n\r\nm\r\n") && body.contains("filename=\"lines.pdf\""))
        let pdf = InkPDF.pages([sum(), sum()])
        #expect(PDFDocument(data: pdf)?.pageCount == 2)
    }

    @Test func signsThatTheOtherReaderSawDifferentlyAreMarked() {
        let reader = WritingReader(settings: ReaderSettings(), learned: LearnedSigns())
        let signs = reader.checked(["p", "=", "1"], against: [ReadSign(#"\rho"#), ReadSign("="), ReadSign("1")])
        #expect(signs.map(\.isUnsure) == [true, false, false])
        #expect(signs[0].choices.first == #"\rho"#)
    }

    // MARK: Formulas of the cards

    private func read(_ tex: String, unsure: [String: Double] = [:]) -> [ReadSign] {
        TeXSigns.split(tex).map { ReadSign($0, sureness: unsure[$0] ?? 1) }
    }

    private var known: KnownFormulas { KnownFormulas([#"Q(s,a) = r + \gamma \max_{a'} Q(s',a')"#, #"V(s) = \sum_a \pi(a|s) Q(s,a)"#, "x"]) }

    @Test(arguments: [
        (#"\mathbb{E}[X]"#, "E[X]"), ("x_t^2", "x^2_t"), (#"x_{t}^{\prime}"#, "x_t'"), (#"\log\left(\frac{1}{2}\right)"#, #"\mathrm{log}(\dfrac12)"#),
        (#"s_{t+1}^{*}"#, #"s^\star_{t+1}"#), (#"\operatorname{argmax}_a Q"#, #"\arg\max_a Q"#), (#"\|x\|"#, #"\lVert x\rVert"#),
    ])
    func twoWaysToWriteItAreTheSameFormula(_ one: String, _ other: String) {
        #expect(FormulaShape.of(TeXSigns.split(one)).map(\.text) == FormulaShape.of(TeXSigns.split(other)).map(\.text))
    }

    @Test func everyStepOfADerivationIsKnown() {
        func steps(_ tex: String) -> [String] { FormulaShape.steps(of: TeXSigns.split(tex)).map { $0.joined(separator: " ") } }
        #expect(steps(#"\begin{aligned} a &= b \\ &= c+d \end{aligned}"#) == ["a = b", "= c + d"])
        #expect(steps("a=b=c") == ["a = b", "b = c"])
        #expect(steps("a=b").isEmpty)
        // Not between brackets, and a matrix stays whole.
        #expect(steps("P(X=x)=p").isEmpty)
        #expect(steps(#"A=\begin{pmatrix}1&2\\3&4\end{pmatrix}"#).isEmpty)
        #expect(KnownFormulas(["V=r+W=r+U"]).nearest(to: read("r+W=r+U")).first?.distance == 0)
    }

    @Test func aFormulaOfACardIsSure() {
        #expect(known.count == 2)
        let signs = known.fitted(read(#"V ( s ) = \sum _ { a } \pi ( a | s ) Q ( s , a )"#, unsure: [#"\pi"#: 0.3]))
        #expect(!signs.contains { $0.isUnsure })
        #expect(ReadLine(strokes: sum(), kind: .formula, signs: signs).guesses(among: known).isEmpty)
    }

    @Test func onlyWhatWasNotClearIsPutRight() {
        let fixed = known.fitted(read("V(5) = \\sum_a n(a|s) Q(s,a)", unsure: ["5": 0.5, "n": 0.4]))
        #expect(fixed.tex == TeXSigns.joined(TeXSigns.split(#"V(s) = \sum_a \pi(a|s) Q(s,a)"#)))
        #expect(fixed.first { $0.text == #"\pi"# }?.others == ["n"])
        // Read clearly: then it is another formula, and only a tap changes it.
        let clear = read(#"V(s) = \sum_a \mu(a|s) Q(s,a)"#)
        #expect(known.fitted(clear) == clear)
        #expect(ReadLine(strokes: sum(), kind: .formula, signs: clear).guesses(among: known) == [#"V(s) = \sum_a \pi(a|s) Q(s,a)"#])
        // Two that are equally near.
        let odd = read("a+b=e", unsure: ["e": 0.2])
        #expect(KnownFormulas(["a+b=c", "a+b=d"]).fitted(odd) == odd)
        let point = known.fitted(read(#"- V(5) = \sum_a \pi(a|s) Q(s,a)"#, unsure: ["5": 0.5]))
        #expect(point.first?.text == "-" && point.tex.contains("V(s)"))
    }

    // MARK: The page

    @Test func everySignOfThePageCanBeTouched() {
        let marked = TypedLinesPage.marked([ReadSign("x"), ReadSign("="), ReadSign(#"\frac"#), ReadSign("{"), ReadSign("1"), ReadSign("}"), ReadSign("{"), ReadSign("2"), ReadSign("}")])
        for number in [0, 1, 4, 7] { #expect(marked.contains("\\class{s\(number)}")) }
        #expect(!marked.contains("s2}") && !marked.contains("s3}"))
    }

    @Test func aPageOnlyGetsTheLettersOfTheApp() throws {
        let root = URL(filePath: "/app")
        let font = try #require(URL(string: "amgi-asset://assets/Fonts/Caveat%5Bwght%5D.ttf"))
        #expect(CardAssetPath.resolve(url: font, mediaRoot: nil, bundleRoot: root)?.path == "/app/Fonts/Caveat[wght].ttf")
        let other = try #require(URL(string: "amgi-asset://assets/Fonts/%2E%2E/%2E%2E/secret.ttf"))
        #expect(CardAssetPath.resolve(url: other, mediaRoot: nil, bundleRoot: root) == nil)
        let readers = try #require(URL(string: "amgi-asset://assets/Readers/texteller_pieces.json"))
        #expect(CardAssetPath.resolve(url: readers, mediaRoot: nil, bundleRoot: root) == nil)
    }

    // MARK: The real readers

    @Test(arguments: FormulaModel.allCases.filter(\.isHere)) func theReadersOfTheAppRead(_ model: FormulaModel) async throws {
        let line = ReadLine(strokes: sum())
        let reader = WritingReader(settings: ReaderSettings(place: .device, model: model), learned: LearnedSigns())
        let clock = ContinuousClock()
        var found: ReadLine?
        for turn in ["first", "second"] {
            let time = try await clock.measure { found = try await reader.read(line, as: .formula) }
            // For the log of the build.
            print("READER \(model.name), \(turn) time: \(time), \(found?.signs.tex ?? "")")
        }
        #expect(found?.signs.tex == "a+b=c")
    }

    @MainActor
    @Test(.enabled(if: FormulaModel.texlet.isHere)) func theLettersOfTheAppAreThere() {
        for letters in Letters.handwritten { #expect(letters.font(size: 20).familyName != "Noteworthy") }
    }
}
