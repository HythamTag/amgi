//
//  Paper.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Theme

/// The paper of a page: its pattern, its colour and what a template prints on it.
struct Paper: Hashable, Sendable {
    var pattern = PaperPattern.squares
    var tint = PaperTint.white
    /// Between two lines, in millimetres.
    var distance = PaperPattern.squares.usualDistance
    var template: PageTemplate?

    static let distances = 3.0...20.0

    /// What a new board has.
    static var board: Paper {
        var paper = Paper()
        paper.choose(.dots)
        return paper
    }

    /// Warm, so that the white boxes of a new map stand out on it.
    static var map: Paper {
        var paper = Paper.board
        paper.tint = .cream
        return paper
    }

    /// Also sets the distance that fits, unless someone chose one.
    mutating func choose(_ new: PaperPattern) {
        if distance == pattern.usualDistance { distance = new.usualDistance }
        pattern = new
    }

    /// Whole millimetres, also when the distance was not one.
    mutating func changeDistance(by step: Double) {
        let next = step > 0 ? (distance + step).rounded(.down) : (distance + step).rounded(.up)
        distance = min(max(next, Self.distances.lowerBound), Self.distances.upperBound)
    }

    /// The template with the pattern that was made for it.
    static func made(for template: PageTemplate, like paper: Paper) -> Paper {
        var new = paper
        new.template = template
        new.choose(template.pattern)
        return new
    }
}

extension Paper: Codable {
    private enum CodingKeys: String, CodingKey { case pattern, tint, distance, template }

    /// Never fails: with the paper, the whole notebook would be unreadable.
    /// What a newer version wrote and this one does not know is left out.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let known = (try? values.decode(String.self, forKey: .pattern)).flatMap(PaperPattern.init(rawValue:)) {
            pattern = known
        }
        tint = (try? values.decode(PaperTint.self, forKey: .tint)) ?? .white
        let wanted = (try? values.decode(Double.self, forKey: .distance)) ?? pattern.usualDistance
        distance = min(max(wanted, Self.distances.lowerBound), Self.distances.upperBound)
        template = (try? values.decode(String.self, forKey: .template)).flatMap(PageTemplate.init(rawValue:))
    }
}

enum PaperPattern: String, CaseIterable, Identifiable, Codable, Sendable {
    case empty, lines, margin, squares, smallSquares, dots

    /// A board has no left edge for a margin.
    static let forBoards: [PaperPattern] = [.empty, .dots, .squares, .lines]

    var id: String { rawValue }

    var usualDistance: Double {
        switch self {
        case .empty, .lines, .margin: 8
        case .squares, .smallSquares, .dots: 5
        }
    }

    var label: String {
        switch self {
        case .empty: L("Empty")
        case .lines: L("Lines")
        case .margin: L("Lines and Margin")
        case .squares: L("Squares")
        case .smallSquares: L("Small Squares")
        case .dots: L("Dots")
        }
    }
}

/// Words and lines for a certain kind of page.
enum PageTemplate: String, CaseIterable, Identifiable, Codable, Sendable {
    case cornell, proof, formulas, algorithm, exam, mistakes, compare, week

    var id: String { rawValue }

    /// What it looks best on. Any other pattern works too.
    var pattern: PaperPattern {
        switch self {
        case .cornell, .algorithm, .exam, .compare: .lines
        case .proof, .formulas, .mistakes, .week: .empty
        }
    }

    var label: String {
        switch self {
        case .cornell: L("Cornell")
        case .proof: L("Proof, Step by Step")
        case .formulas: L("Formula Sheet")
        case .algorithm: L("Algorithm")
        case .exam: L("Exam Answer")
        case .mistakes: L("My Mistakes")
        case .compare: L("Compare Two")
        case .week: L("Week Plan")
        }
    }
}
