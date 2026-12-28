//
//  HowTo.swift
//  SubjectsFeature
//

import Foundation
import Theme

/// Something worth knowing, as a short moving picture with three steps.
enum HowTo: String, CaseIterable, Identifiable, Hashable {
    case loop, hands, beside, cover, map, pen, type, times, exam, search

    var id: Self { self }

    var title: String {
        switch self {
        case .loop: L("Loop a Piece")
        case .hands: L("Move What You Wrote")
        case .beside: L("Space Beside the Slide")
        case .cover: L("Test Yourself on the Slide")
        case .map: L("Draw a Map")
        case .pen: L("Scribble and Hold")
        case .type: L("Writing Becomes Type")
        case .times: L("Your Own Times")
        case .exam: L("Practice Exam")
        case .search: L("Find Anything")
        }
    }

    var subtitle: String {
        switch self {
        case .loop: L("a card in five seconds")
        case .hands: L("with one finger")
        case .beside: L("for a long derivation")
        case .cover: L("cover, guess, look")
        case .map: L("with the pencil alone")
        case .pen: L("delete, and draw clean shapes")
        case .type: L("words and formulas")
        case .times: L("when a card comes back")
        case .exam: L("with clock and points")
        case .search: L("slides, cards and writing")
        }
    }

    var symbol: String {
        switch self {
        case .loop: "lasso"
        case .hands: "hand.draw"
        case .beside: "square.and.pencil"
        case .cover: "eye.slash"
        case .map: NotebookKind.map.symbol
        case .pen: "scribble"
        case .type: "textformat"
        case .times: "clock"
        case .exam: "checkmark.seal"
        case .search: "magnifyingglass"
        }
    }

    var steps: [String] {
        switch self {
        case .loop: [
            L("Open a slide and tap the AI Pen."),
            L("Draw around a formula, a sentence or a picture."),
            L("Tap New Card. The piece is the question, you write the answer."),
        ]
        case .hands: [
            L("Hold a word or a formula with a finger. It lifts: move it, or make it larger at a corner or with two fingers."),
            L("Hold an empty spot and drag. The box chooses everything it touches, and a tap adds one more thing."),
            L("With the lasso you draw around it yourself. Undo takes the whole change back."),
        ]
        case .beside: [
            L("Take the AI Pen, loop the formula and tap Write Beside It."),
            L("Paper opens next to the slide. It grows as long as you write."),
            L("The slide shows a small line where the derivation is. Tap it to open it again."),
            L("A whole file fits there too: choose Open a Second File behind the three dots."),
        ]
        case .cover: [
            L("Take the AI Pen, loop a piece and tap Cover for Testing."),
            L("Choose Test at the top of the page. The piece is hidden."),
            L("Say it to yourself, then tap the cover and look."),
            L("On a map, Test can also give you empty paper: draw the map from memory and compare."),
        ]
        case .map: [
            L("In a folder, tap Add and then New Map."),
            L("Write anywhere, or draw a box first. A line out of a box makes the next one."),
            L("Tap a box with a finger to change it, and hold it to move it. Two fingers make it larger or smaller."),
            L("A loop around several boxes chooses all of them."),
        ]
        case .pen: [
            L("Scribble over a word, a line or a box, and it is gone."),
            L("Draw a line, a circle or a corner and hold the pen still at the end. It becomes a clean shape."),
            L("Undo takes both back. You can turn them off in the settings, at Writing."),
        ]
        case .type: [
            L("Write as you always do. A formula can stand in the middle of a sentence."),
            L("Loop it and tap Turn Into Type. On a map and on new cards it happens by itself."),
            L("Tap a marked sign if it is wrong. Your own writing is never lost."),
        ]
        case .times: [
            L("Open a deck and tap Timing."),
            L("Choose My own times, or Until the exam."),
            L("Set after how long a card comes back. You see at once what that means for each day."),
        ]
        case .exam: [
            L("Open a folder and choose Practice. Take an old exam, or one made of your cards."),
            L("Write your answers with the pencil. The clock runs."),
            L("Hand in, compare with the solution and give yourself points."),
        ]
        case .search: [
            L("Tap Search on the left."),
            L("Type a word. Small mistakes don't matter."),
            L("You see slides, cards, your own writing and what was said in the lecture."),
        ]
        }
    }
}
