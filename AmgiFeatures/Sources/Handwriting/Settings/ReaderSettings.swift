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
        case automatic, computer, gemini, online, device

        package var id: String { rawValue }

        package static var choices: [Place] { [.device, .automatic, .computer, .gemini] }

        package var label: String {
            switch self {
            case .automatic: L("Automatic")
            case .computer: AssistantKind.computer.name
            case .gemini: AssistantKind.gemini.name
            case .online: "PaddleOCR"
            case .device: L("On-device only")
            }
        }

        /// It has everything it needs to be asked.
        package var isSetUp: Bool {
            switch self {
            case .automatic, .device: true
            case .computer: AssistantKind.computer.isSetUp
            case .gemini: AssistantKind.gemini.isSetUp
            case .online: OnlineToken.value != nil
            }
        }

        /// Who is asked over the network, one after the other until somebody
        /// answers. PaddleOCR is deliberately not part of this route.
        /// - Parameter model: reads on this iPad. Nobody weaker is asked.
        package func helpers(beside model: FormulaModel, isSetUp: (Place) -> Bool = \.isSetUp) -> [Place] {
            switch self {
            case .automatic: [.computer, .gemini].filter(isSetUp)
            case .computer, .gemini: [self].filter(isSetUp)
            case .online: []
            case .device: []
            }
        }
    }

    package enum Checking: String, CaseIterable, Identifiable, Sendable {
        case whenUncertain, always

        package var id: String { rawValue }

        package var label: String {
            switch self {
            case .whenUncertain: L("When local reading is uncertain")
            case .always: L("After every local reading")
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
        package static let checking = "handwriting.checking"
        package static let languages = "handwriting.languages"
        package static let marksUnsure = "handwriting.marksUnsure"
        package static let whileWriting = "handwriting.whileWriting"
        package static let learns = "handwriting.learns"
        package static let letters = "handwriting.letters"
        package static let wait = "handwriting.wait"
        package static let preview = "handwriting.preview"
        package static let cardFormulaSuggestions = "handwriting.cardFormulaSuggestions"
    }

    /// How long the pen rests before writing turns into type, in seconds.
    package static let standardWait: TimeInterval = 2
    package static let waits: [TimeInterval] = [1, 2, 3, 5]

    package static func wait(_ defaults: UserDefaults) -> TimeInterval {
        let chosen = defaults.double(forKey: Keys.wait)
        return chosen > 0 ? min(max(chosen, 0.5), 60) : standardWait
    }

    /// The part of the wait after which the readers begin. Those of this iPad
    /// start early, so that the type is there when the pen has rested long
    /// enough. Others are asked only once.
    package static var early: Double { current.place.helpers(beside: current.model).isEmpty ? 0.5 : 1 }

    package var place = Place.device
    package var model = FormulaModel.standard
    package var checking = Checking.whenUncertain
    package var languages = Languages.english

    package init(
        place: Place = .device, model: FormulaModel = .standard,
        languages: Languages = .english, checking: Checking = .whenUncertain
    ) {
        self.place = place
        self.model = model
        self.languages = languages
        self.checking = checking
    }

    package init(_ defaults: UserDefaults) {
        let savedPlace = defaults.string(forKey: Keys.place).flatMap(Place.init)
        place = savedPlace == .online ? .device : savedPlace ?? .device
        model = defaults.string(forKey: Keys.model).flatMap(FormulaModel.init) ?? .standard
        checking = defaults.string(forKey: Keys.checking).flatMap(Checking.init) ?? .whenUncertain
        languages = defaults.string(forKey: Keys.languages).flatMap(Languages.init) ?? .english
    }

    package static var current: ReaderSettings { ReaderSettings(.standard) }

    /// Whether corrections change what is read next.
    package static var learns: Bool { UserDefaults.standard.object(forKey: Keys.learns) as? Bool ?? true }
    package static var suggestsCardFormulas: Bool {
        UserDefaults.standard.object(forKey: Keys.cardFormulaSuggestions) as? Bool ?? true
    }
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
