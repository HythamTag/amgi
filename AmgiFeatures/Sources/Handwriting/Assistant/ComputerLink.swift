//
//  ComputerLink.swift
//  Handwriting
//

import AppCore
import CryptoKit
package import Foundation

/// The way to the helper on my own computer, and the key that only the two of
/// them have. The helper shows it as a picture with a code to scan.
package struct ComputerLink: Codable, Equatable, Identifiable, Sendable {
    package let host: String
    package let port: Int
    let key: Data

    package var id: String { "\(host):\(port)" }

    /// Of `amgi://computer?host=…&port=…&key=…`.
    package init?(url: URL) {
        guard url.scheme == "amgi", url.host() == "computer",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let host = items.first(where: { $0.name == "host" })?.value, let port = items.first(where: { $0.name == "port" })?.value.flatMap(Int.init),
              let text = items.first(where: { $0.name == "key" })?.value, let key = Self.bytes(of: text)
        else { return nil }
        self.init(host: host, port: port, key: key)
    }

    init?(host: String, port: Int, key: Data) {
        guard !host.isEmpty, host.count < 200, host.wholeMatch(of: /[A-Za-z0-9.\-]+/) != nil, (1...65_535).contains(port), key.count == 32 else { return nil }
        self.host = host
        self.port = port
        self.key = key
    }

    private static func bytes(of text: String) -> Data? {
        let usual = text.replacing("-", with: "+").replacing("_", with: "/")
        return Data(base64Encoded: usual + String(repeating: "=", count: (4 - usual.count % 4) % 4))
    }

    // MARK: Locked messages

    /// `name` says what it is for, so that no message can stand for another.
    func seal(_ data: Data, as name: String) throws -> Data {
        guard let sealed = try AES.GCM.seal(data, using: SymmetricKey(data: key), authenticating: Data(name.utf8)).combined else { throw AssistantError.badAnswer }
        return sealed
    }

    func open(_ data: Data, as name: String) throws -> Data {
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: SymmetricKey(data: key), authenticating: Data(name.utf8))
        } catch {
            throw AssistantError.wrongKey
        }
    }

    // MARK: The keychain

    private static let secret = DeviceSecret(service: "com.amgiapp.assistant", account: "computer")

    package static var saved: ComputerLink? { secret.data.flatMap { try? JSONDecoder().decode(ComputerLink.self, from: $0) } }

    /// `nil` forgets it. Returns whether it worked.
    @discardableResult
    package static func save(_ link: ComputerLink?) -> Bool {
        AssistantDesk.forget(.computer)
        return secret.save(link.flatMap { try? JSONEncoder().encode($0) })
    }
}
