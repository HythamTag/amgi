//
//  VideoLink.swift
//  SubjectsFeature
//

import Foundation

/// A video on the internet. The app keeps its address and nothing else: it is
/// played where it lies.
struct VideoLink: Codable, Equatable, Sendable {
    let address: URL
    /// What it is called there. `nil` until someone has asked.
    var name: String?
}

/// How a video is played.
enum VideoSite: Equatable, Sendable {
    /// Apple's player can take it, from the iPad or from the internet.
    case film
    /// Only in YouTube's own player.
    case youTube(String)
    /// Any other page with a video in it.
    case page(URL)

    init(_ address: URL) {
        let parts = URLComponents(url: address, resolvingAgainstBaseURL: false)
        let host = VideoLink.host(parts?.host), path = (parts?.path ?? "").split(separator: "/").map(String.init)
        if let id = VideoLink.youTubeID(parts) {
            self = .youTube(id)
        } else if ["mp4", "m4v", "mov", "m3u8"].contains(address.pathExtension.lowercased()) {
            self = .film
        } else if host == "vimeo.com", let id = path.first, id.allSatisfy(\.isNumber) {
            // The page around it leaves no room for the video.
            let secret = path.count > 1 ? "?h=" + path[1] : ""
            self = .page(URL(string: "https://player.vimeo.com/video/" + id + secret) ?? address)
        } else if host == "drive.google.com", path.count > 2, path[0] == "file", path[1] == "d" {
            self = .page(URL(string: "https://drive.google.com/file/d/" + path[2] + "/preview") ?? address)
        } else {
            self = .page(address)
        }
    }
}

extension VideoLink {
    /// A link from a text, and the second where someone wanted it to begin.
    struct Found: Equatable {
        let link: VideoLink
        var start: Double?
    }

    /// Everything in a text that can be a video: one link, a list of them, or
    /// the code that a page offers for its player.
    static func found(in text: String) -> [Found] {
        var all: [Found] = []
        for word in text.split(whereSeparator: { $0.isWhitespace || "\"'<>“”„()[]".contains($0) }) {
            guard let one = found(word), !all.contains(where: { $0.link.address == one.link.address }) else { continue }
            all.append(one)
        }
        return all
    }

    private static func found(_ word: Substring) -> Found? {
        let word = word.trimmingCharacters(in: CharacterSet(charactersIn: ".,;"))
        let hasScheme = word.contains("://")
        // "slides.pdf" is no link, "youtu.be/abc" is one.
        guard hasScheme || word.contains("/"), var parts = URLComponents(string: hasScheme ? word : "https://" + word) else { return nil }
        guard ["http", "https"].contains(parts.scheme?.lowercased() ?? "") else { return nil }
        let names = (parts.host ?? "").split(separator: ".")
        guard names.count > 1, let last = names.last, last.count > 1, last.allSatisfy(\.isLetter) else { return nil }
        // The app opens nothing without a lock.
        parts.scheme = "https"
        if let id = youTubeID(parts) {
            // One address for all the ways to write it.
            guard let address = URL(string: "https://www.youtube.com/watch?v=" + id) else { return nil }
            return Found(link: VideoLink(address: address), start: start(parts))
        }
        // A channel or a list of videos has no video to play.
        guard !youTube.contains(host(parts.host)), let address = parts.url else { return nil }
        return Found(link: VideoLink(address: address))
    }

    private static let youTube = ["youtube.com", "youtu.be", "youtube-nocookie.com"]

    fileprivate static func host(_ host: String?) -> String {
        let host = host?.lowercased() ?? ""
        return ["www.", "m.", "music."].first { host.hasPrefix($0) }.map { String(host.dropFirst($0.count)) } ?? host
    }

    fileprivate static func youTubeID(_ parts: URLComponents?) -> String? {
        guard let parts, youTube.contains(host(parts.host)) else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        let id: String? = if host(parts.host) == "youtu.be" {
            path.first
        } else if path.first == "watch" {
            parts.queryItems?.first { $0.name == "v" }?.value
        } else if path.count > 1, ["embed", "shorts", "live", "v"].contains(path[0]) {
            path[1]
        } else {
            nil
        }
        guard let id, id.count == 11, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        return id
    }

    /// "90", "90s" and "1h2m3s".
    private static func start(_ parts: URLComponents) -> Double? {
        guard let text = parts.queryItems?.first(where: { $0.name == "t" || $0.name == "start" })?.value else { return nil }
        var all = 0.0, number = ""
        for sign in text + "s" {
            if sign.isNumber {
                number.append(sign)
            } else if let value = Double(number) {
                all += value * (sign == "h" ? 3600 : sign == "m" ? 60 : 1)
                number = ""
            }
        }
        return all > 0 ? all : nil
    }

    // MARK: Names

    /// "YouTube", or where else it lies.
    static func site(of address: URL) -> String {
        let host = host(address.host())
        return youTube.contains(host) ? "YouTube" : host == "vimeo.com" ? "Vimeo" : host
    }

    /// Until its real name is known.
    var shortName: String {
        if let name, !name.isEmpty { return name }
        guard VideoSite(address) == .film else { return Self.site(of: address) }
        return address.deletingPathExtension().lastPathComponent
    }

    /// Sites like YouTube tell the name of a video to everybody who asks.
    var question: URL? {
        let site = switch VideoSite(address) {
        case .youTube: "https://www.youtube.com/oembed"
        case .page where Self.host(address.host()) == "vimeo.com": "https://vimeo.com/api/oembed.json"
        case .film, .page: ""
        }
        return URL(string: site)?.appending(queryItems: [URLQueryItem(name: "url", value: address.absoluteString), URLQueryItem(name: "format", value: "json")])
    }

    static func name(in answer: Data) -> String? {
        struct Answer: Decodable { let title: String? }
        return (try? JSONDecoder().decode(Answer.self, from: answer))?.title
    }
}
