//
//  OnlineReader.swift
//  Handwriting
//

import CoreGraphics
import Foundation

/// PaddleOCR on the internet. It gets a PDF with nothing but the lines that
/// someone looped, one on each page, and no name or other text.
struct OnlineReader: Sendable {
    /// Of the account at PaddleOCR.
    let token: String
    var session = URLSession.shared

    private static let jobs = "https://paddleocr.aistudio-app.com/api/v2/ocr/jobs"
    private static let model = "PaddleOCR-VL-1.8"
    /// The pages hold single formulas, so it must not look for paragraphs.
    private static let options = """
        {"useDocOrientationClassify":false,"useDocUnwarping":false,"useChartRecognition":false,"useLayoutDetection":false,"promptLabel":"formula"}
        """
    private static let patience = 25.0

    /// The LaTeX of each line, empty where nothing was found.
    func read(_ lines: [[InkStroke]]) async throws -> [String] {
        guard !lines.isEmpty else { return [] }
        let start = Date.now
        let job = try await send(InkPDF.pages(lines))
        while Date.now.timeIntervalSince(start) < Self.patience {
            try await Task.sleep(for: .milliseconds(700))
            let state = try await ask(job)
            switch state.state {
            case "done":
                guard let address = state.resultUrl?.jsonUrl, let url = URL(string: address), url.scheme == "https" else { throw ReadingError.badAnswer }
                let found = Self.pages(in: try await load(URLRequest(url: url)))
                guard found.count == lines.count else { throw ReadingError.badAnswer }
                return found
            case "failed": throw ReadingError.badAnswer
            default: continue
            }
        }
        throw ReadingError.tooSlow
    }

    // MARK: Requests

    private struct Answer<Content: Decodable>: Decodable { let data: Content? }
    private struct Job: Decodable { let jobId: String }
    private struct State: Decodable {
        struct Result: Decodable { let jsonUrl: String? }
        let state: String
        let resultUrl: Result?
    }

    private func request(_ address: String) throws -> URLRequest {
        guard let url = URL(string: address) else { throw ReadingError.badAnswer }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func load(_ request: URLRequest) async throws -> Data {
        let (data, answer) = try await session.data(for: request)
        switch (answer as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        case 401, 403: throw ReadingError.wrongToken
        case 429: throw ReadingError.tooMuch
        default: throw ReadingError.badAnswer
        }
    }

    private func send(_ pdf: Data) async throws -> String {
        var request = try request(Self.jobs)
        let form = OnlineForm(fields: [("model", Self.model), ("optionalPayload", Self.options)], file: pdf)
        request.httpMethod = "POST"
        request.setValue(form.type, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.body
        guard let job = try? JSONDecoder().decode(Answer<Job>.self, from: await load(request)).data else { throw ReadingError.badAnswer }
        return job.jobId
    }

    private func ask(_ job: String) async throws -> State {
        guard let name = job.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))) else { throw ReadingError.badAnswer }
        guard let state = try? JSONDecoder().decode(Answer<State>.self, from: await load(request(Self.jobs + "/" + name))).data else {
            throw ReadingError.badAnswer
        }
        return state
    }

    // MARK: The answer

    private struct Line: Decodable {
        struct Result: Decodable {
            struct Page: Decodable {
                struct Markdown: Decodable { let text: String? }
                let markdown: Markdown?
            }
            let layoutParsingResults: [Page]?
        }
        let result: Result?
    }

    /// One line of the file for some of the pages.
    static func pages(in data: Data) -> [String] {
        data.split(separator: UInt8(ascii: "\n")).flatMap { line in
            ((try? JSONDecoder().decode(Line.self, from: line))?.result?.layoutParsingResults ?? []).map { plain($0.markdown?.text ?? "") }
        }
    }

    /// Without the signs that say “here is a formula”.
    static func plain(_ text: String) -> String { bare(text.replacing(/<[^<>]{1,200}>/, with: "")) }

    /// The same for a reader that writes no tags: there `<` is always a sign.
    static func bare(_ text: String) -> String {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for (start, end) in [("$$", "$$"), ("\\[", "\\]"), ("\\(", "\\)"), ("$", "$")] where text.count > start.count + end.count {
            if text.hasPrefix(start), text.hasSuffix(end) { text = String(text.dropFirst(start.count).dropLast(end.count)) }
        }
        return text.replacing("$", with: "").replacing("\n", with: " ").trimmingCharacters(in: .whitespaces)
    }
}

/// The body of a form with one file.
struct OnlineForm {
    let type: String
    let body: Data

    init(fields: [(name: String, value: String)], file: Data, boundary: String = UUID().uuidString) {
        type = "multipart/form-data; boundary=\(boundary)"
        var body = Data()
        for field in fields {
            body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field.name)\"\r\n\r\n\(field.value)\r\n".utf8)
        }
        body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"lines.pdf\"\r\nContent-Type: application/pdf\r\n\r\n".utf8)
        body += file + Data("\r\n--\(boundary)--\r\n".utf8)
        self.body = body
    }
}

/// Black lines on white, one line of writing on each page.
enum InkPDF {
    private static let width: CGFloat = 550, margin: CGFloat = 50

    static func pages(_ lines: [[InkStroke]]) -> Data {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData), let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { return Data() }
        for strokes in lines {
            let area = strokes.bounds
            // Two short signs should not fill the whole page.
            let scale = min((width - 2 * margin) / max(area.width, 1), 40 / InkLines.letterHeight(of: strokes.map(\.bounds)))
            var page = CGRect(x: 0, y: 0, width: width, height: area.height * scale + 2 * margin)
            context.beginPage(mediaBox: &page)
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(page)
            // In a PDF the first line is at the bottom.
            context.translateBy(x: margin, y: page.height - margin)
            context.scaleBy(x: scale, y: -scale)
            context.translateBy(x: -area.minX, y: -area.minY)
            context.setStrokeColor(gray: 0, alpha: 1)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(2.4 / scale)
            for stroke in strokes {
                context.move(to: stroke.points[0])
                // A dot is a line to itself.
                for point in stroke.points.count == 1 ? stroke.points[...] : stroke.points.dropFirst() { context.addLine(to: point) }
                context.strokePath()
            }
            context.endPage()
        }
        context.closePDF()
        return data as Data
    }
}
