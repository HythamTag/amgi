//
//  HowTo.swift
//  SubjectsFeature
//

import Foundation
import Theme

/// Something worth knowing, as a short moving picture with three steps.
enum HowTo: String, CaseIterable, Identifiable, Hashable {
    case add, study, ask, loop, hands, beside, watch, cover, map, pen, type, times, exam, search

    var id: Self { self }

    var title: String {
        switch self {
        case .add: L("Add a Lecture")
        case .study: L("Study One Lecture")
        case .ask: L("Ask About Anything")
        case .loop: L("Make a Card From a Piece")
        case .hands: L("Move What You Wrote")
        case .beside: L("Space for Your Notes")
        case .watch: L("Watch the Lecture")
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
        case .add: L("from any app")
        case .study: L("everything about it in one place")
        case .ask: L("circle it with the AI Pen")
        case .loop: L("in five seconds")
        case .hands: L("with one finger")
        case .beside: L("beside a slide or below it")
        case .watch: L("beside your slides")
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
        case .add: "doc.badge.plus"
        case .study: "play.circle"
        case .ask: "sparkles"
        case .loop: "lasso"
        case .hands: "hand.draw"
        case .beside: "square.and.pencil"
        case .watch: "play.rectangle"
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
        case .add: [
            L("On Home, tap Add Lecture and choose a PDF. You can also choose a whole folder of them."),
            L("Or start in the other app, such as the browser: tap Share on the PDF, then Amgi, then the folder. The lecture opens at once."),
            L("With both apps side by side you can also drag the PDF onto the folder."),
        ]
        case .ask: [
            L("Tap the AI Pen and circle a formula, a sentence or a picture. Your own pen comes back by itself."),
            L("A small window opens beside it. Tap Explain or Solve, or write your own question."),
            L("The answer comes in the same window. Go on asking, make a card of it, or put it on the page."),
        ]
        case .loop: [
            L("On a slide, take the lasso. Or hold an empty spot with a finger and drag."),
            L("Draw around a formula, a sentence or a picture."),
            L("Tap New Card. The piece is the question. Write the answer, or tap Circle the Answer when it is on a page already."),
        ]
        case .hands: [
            L("Hold a word or a formula with a finger. It lifts: move it, also to the next page, or make it larger at a corner or with two fingers."),
            L("Hold an empty spot and drag. The box chooses everything it touches, and a tap adds one more thing."),
            L("With the lasso you draw around it yourself. A tap on the frame shows what you can do with it."),
            L("Tap with two fingers to undo, and with three to bring it back."),
        ]
        case .study: [
            L("Tap the round Study button, on a lecture in its folder or at the top while it is open."),
            L("You see where you stopped reading, its videos and its cards, what you can test from memory, its worksheets, and what old exams ask about it."),
            L("It all comes by the names: the deck “Lecture 4” belongs to the file “04 - Value Based Methods”."),
        ]
        case .beside: [
            L("In a lecture, tap Page at the top. Choose empty paper on the right, on the left or below, or a new page behind the slide. The PDF itself stays as it is."),
            L("Pull the small handle at its edge with a finger, as wide or as long as you like. Your writing is never cut off."),
            L("For something long, such as a derivation or an example, draw around the place with the lasso and choose Side Page behind More. A small line on the slide opens it again."),
            L("A whole file fits there too: choose Open a Second File behind the three dots. Hold its bar and pull it to any edge, or use the button in the bar."),
        ]
        case .watch: [
            L("In a lecture, tap the video button at the top. The first time, choose the folder with your videos or paste a link. They stay where they are."),
            L("A lecture can have several videos. Tap the name above the video: there you change to another one, add, rename and sort them."),
            L("Drag the window anywhere, or push it over an edge: it stays there, and the slides make room. Its round corner changes the size."),
            L("The slides turn with the video. The button with the lines shows what was said, and all pages with their times."),
            L("Tap the flag to mark a moment, or make a card of what is said."),
        ]
        case .cover: [
            L("Take the lasso, draw around a piece and tap Cover."),
            L("Choose Test at the top of the page. The piece is hidden."),
            L("Say it to yourself, then tap the cover and look."),
            L("On a map, Test can also give you empty paper: draw the map from memory and compare."),
        ]
        case .map: [
            L("In a folder, tap Add and then New Map."),
            L("Write anywhere, or draw a box first. A line out of a box makes the next one. A word on a line says what the line means."),
            L("Tap a box with a finger to change it, and hold it to move it. Two fingers make it larger or smaller."),
            L("A loop around several boxes chooses all of them."),
            L("Each thing in a chosen box has a small handle at the side. Drag it up or down for another order, or out of the box."),
            L("Choose Read at the top, and nothing moves by accident."),
        ]
        case .pen: [
            L("Scribble over a word or a line, and it is gone. Over the edge of a box, the whole box goes. What will go turns red first."),
            L("Draw a line, a circle or a corner and hold the pen still at the end. It becomes a clean shape."),
            L("Undo takes both back. You can turn them off in the settings, at Writing and then More."),
        ]
        case .type: [
            L("Write as you always do. A formula can stand in the middle of a sentence."),
            L("Hold it with a finger and choose Turn Into Type. On a map and on new cards it happens by itself."),
            L("Below an equation you see how it is read. Right? Do nothing. A wrong sign? Tap it there, or scribble over it and write it again."),
            L("Something is wrong or missing? Tap it with the pencil. Your own writing comes back: change it, and it becomes type again."),
        ]
        case .times: [
            L("Open a deck and tap Timing."),
            L("Choose My own times, or Until the exam."),
            L("Set after how long a card comes back. You see at once what that means for each day."),
        ]
        case .exam: [
            L("Open a folder and choose Practice. Take an old exam, one made of your cards, or all exercises about one topic."),
            L("Write your answers with the pencil. If the exam has an answer sheet, it lies beside the questions. The clock runs."),
            L("Hand in, compare with the solution and give yourself points. For a question you missed, tap Make a Card and circle the question and its answer."),
        ]
        case .search: [
            L("Tap Search on the left."),
            L("Type a word. Small mistakes don't matter."),
            L("You see slides, cards, your own writing and what was said in the lecture."),
        ]
        }
    }
}
