//
//  LastSteps.swift
//  AppCore
//

public import Foundation

/// What someone did just now, for “Something's Wrong”. It is only in the memory
/// of the app until they save it, and it says what was done, never what was
/// written.
@MainActor
public enum LastSteps {
    private static var steps: [(date: Date, what: String)] = []
    private static let most = 300

    public static func note(_ what: String) {
        steps.append((.now, what))
        if steps.count > most { steps.removeFirst(steps.count - most) }
    }

    /// The oldest first, with the seconds before now.
    public static func lines(at now: Date = .now) -> [String] {
        steps.map { step in "\(step.date.timeIntervalSince(now).formatted(.number.precision(.fractionLength(1)))) s  \(step.what)" }
    }
}
