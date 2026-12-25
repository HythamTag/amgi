//
//  ReaderSettings.swift
//  Handwriting
//

package import Foundation
import Security
import Theme

/// How writing is turned into type.
package struct ReaderSettings: Equatable, Sendable {
    package enum Place: String, CaseIterable, Identifiable, Sendable {
        case automatic, online, device

        package var id: String { rawValue }

        package var label: String {
            switch self {
            case .automatic: L("Automatic")
            case .online: L("Online")
            case .device: L("This iPad")
            }
        }
    }

    package enum Languages: String, CaseIterable, Identifiable, Sendable {
        case english, german, both

        package var id: String { rawValue }

        package var label: String {
            switch self {
            case .english: L("English")
            case .german: L("German")
            case .both: L("English and German")
            }
        }

        /// The first one counts most.
        var codes: [String] {
            switch self {
            case .english: ["en-US"]
            case .german: ["de-DE"]
            case .both: ["en-US", "de-DE"]
            }
        }
    }

    package enum Keys {
        package static let place = "handwriting.place"
        package static let model = "handwriting.model"
        package static let languages = "handwriting.languages"
        package static let marksUnsure = "handwriting.marksUnsure"
        package static let whileWriting = "handwriting.whileWriting"
        package static let learns = "handwriting.learns"
        package static let letters = "handwriting.letters"
    }

    package var place = Place.automatic
    package var model = FormulaModel.texlet
    package var languages = Languages.english

    package init(place: Place = .automatic, model: FormulaModel = .texlet, languages: Languages = .english) {
        self.place = place
        self.model = model
        self.languages = languages
    }

    package init(_ defaults: UserDefaults) {
        place = defaults.string(forKey: Keys.place).flatMap(Place.init) ?? .automatic
        model = defaults.string(forKey: Keys.model).flatMap(FormulaModel.init) ?? .texlet
        languages = defaults.string(forKey: Keys.languages).flatMap(Languages.init) ?? .english
    }

    package static var current: ReaderSettings { ReaderSettings(.standard) }

    /// Whether corrections change what is read next.
    package static var learns: Bool { UserDefaults.standard.object(forKey: Keys.learns) as? Bool ?? true }
}

/// The token of the online reader. It stays in the keychain of this device.
package enum OnlineToken {
    /// Where someone gets one.
    package static let page = URL(string: "https://aistudio.baidu.com/account/accessToken")

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.amgiapp.handwriting",
            kSecAttrAccount as String: "paddleocr",
        ]
    }

    package static var value: String? {
        var found: CFTypeRef?
        let wanted = query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        guard unsafe SecItemCopyMatching(wanted as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// `nil` forgets it. Returns whether it worked.
    @discardableResult
    package static func save(_ token: String?) -> Bool {
        guard let token = token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            return [errSecSuccess, errSecItemNotFound].contains(SecItemDelete(query as CFDictionary))
        }
        let data = [kSecValueData as String: Data(token.utf8)]
        // In place, so that a failure does not lose the old one.
        let update = SecItemUpdate(query as CFDictionary, data as CFDictionary)
        guard update == errSecItemNotFound else { return update == errSecSuccess }
        let new = query.merging(data) { $1 }
            .merging([kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }
}
