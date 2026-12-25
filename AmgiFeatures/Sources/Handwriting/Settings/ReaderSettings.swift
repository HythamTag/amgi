//
//  ReaderSettings.swift
//  Handwriting
//

import AppCore
package import Foundation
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
        package var codes: [String] {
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

    private static let secret = DeviceSecret(service: "com.amgiapp.handwriting", account: "paddleocr")

    package static var value: String? {
        secret.data.flatMap { String(data: $0, encoding: .utf8) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// `nil` forgets it. Returns whether it worked.
    @discardableResult
    package static func save(_ token: String?) -> Bool {
        let token = token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return secret.save(token.isEmpty ? nil : Data(token.utf8))
    }
}
