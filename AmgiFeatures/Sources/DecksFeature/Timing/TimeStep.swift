//
//  TimeStep.swift
//  DecksFeature
//

/// How long until a card comes back: "10 minutes", "3 days".
struct TimeStep: Equatable, Hashable, Sendable {
    enum Unit: Int, CaseIterable, Sendable {
        case minutes = 1
        case hours = 60
        case days = 1440
    }

    var amount: Int {
        didSet { amount = Self.valid(amount) }
    }
    var unit: Unit

    static let amounts = 1...365

    init(_ amount: Int, _ unit: Unit) {
        self.amount = Self.valid(amount)
        self.unit = unit
    }

    /// The engine keeps times as minutes. Takes the largest unit that fits.
    init(minutes: Float) {
        let whole = Int(max(1, minutes.isFinite ? minutes.rounded() : 1))
        let unit = Unit.allCases.last { whole % $0.rawValue == 0 && whole >= $0.rawValue } ?? .minutes
        self.init(whole / unit.rawValue, unit)
    }

    var minutes: Float { Float(amount * unit.rawValue) }

    /// Whole days until the card comes back; 0 is later on the same day.
    var days: Int { Int(minutes) / Unit.days.rawValue }

    private static func valid(_ amount: Int) -> Int { min(max(amount, amounts.lowerBound), amounts.upperBound) }
}
