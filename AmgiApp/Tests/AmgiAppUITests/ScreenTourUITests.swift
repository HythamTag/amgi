import Foundation
import UIKit
import XCTest

/// Walks through the main screens and keeps a picture of each, so that a
/// design change can be compared with the version before it. Run it on a
/// simulator that holds `Tests/Fixtures/demo.anki2`.
@MainActor
final class ScreenTourUITests: TourCase {
    func testLandscape() { tour("landscape", orientation: .landscapeLeft) }
    func testPortrait() { tour("portrait", orientation: .portrait) }
    func testDark() { tour("dark", orientation: .landscapeLeft, appearance: .dark) }

    /// The menu at the side: beside the page, put away, and over an upright
    /// page. There is no bar on top, and one button for the menu.
    func testAMenu() {
        launch(.landscapeLeft, .light)
        shot("menu-1-beside", settle: 2)
        for place in ["Cards", "All Cards", "Plan", "Progress", "Settings", "Reinforcement Learning", "Search"] {
            open(place)
            shot("menu-2-\(place.lowercased())", settle: 2)
            let onTop = app.tabBars.buttons["Home"].firstMatch
            XCTAssertFalse(onTop.exists && onTop.isHittable, "The bar on top shows on \(place)")
            XCTAssertEqual(app.buttons.matching(identifier: "menu.show").count, 0, "A second menu button on \(place)")
        }
        tap(app.buttons["menu.hide"].firstMatch)
        shot("menu-3-put-away", settle: 2)
        for place in ["Cards", "Settings", "Home"] {
            open(place)
            shot("menu-4-away-\(place.lowercased())", settle: 2)
        }
        // `open` leaves the menu there, as a hand would.
        XCTAssertTrue(app.buttons["menu.hide"].firstMatch.isHittable)
        XCUIDevice.shared.orientation = .portrait
        shot("menu-5-portrait", settle: 3)
        tap(app.buttons["menu.show"].firstMatch)
        shot("menu-6-over-the-page", settle: 2)
        tap(app.descendants(matching: .any)["menu.close"].firstMatch)
        shot("menu-7-closed", settle: 1)
        for place in ["Cards", "All Cards", "Reinforcement Learning"] {
            open(place)
            shot("menu-8-portrait-\(place.lowercased())", settle: 2)
        }
    }

    /// Home on the first day and later, and everything that begins there.
    func testBegin() {
        launch(.landscapeLeft, .light)
        shot("home-1-landscape", settle: 4)
        tap(app.buttons["home.continue"].firstMatch)
        shot("home-2-lecture", settle: 4)
        tapFront("Close")
        shot("home-3-after", settle: 3)
        tap(app.buttons["home.new.book.closed"].firstMatch)
        shot("home-4-which-folder", settle: 1)
        tap(app.buttons["home.in.Reinforcement Learning"].firstMatch)
        shot("home-5-notebook", settle: 3)
        tap(app.buttons["Cancel"].firstMatch)
        open("Home")
        tap(app.buttons["home.task"].firstMatch)
        shot("home-6-task", settle: 2)
        tap(app.buttons["Cancel"].firstMatch)
        app.swipeUp()
        shot("home-7-below", settle: 2)
        XCUIDevice.shared.orientation = .portrait
        shot("home-8-portrait", settle: 3)
        open("Reinforcement Learning")
        shot("home-9-folder-portrait", settle: 4)
        tap(app.segmentedControls.buttons["Cards"].firstMatch)
        shot("home-10-folder-cards-portrait", settle: 3)
        // Last, because the files belong to another app.
        open("Home")
        tap(app.buttons["home.new.doc.badge.plus"].firstMatch)
        tap(app.buttons["home.in.Reinforcement Learning"].firstMatch)
        shot("home-11-add-lecture", settle: 4)
    }

    /// The sheets and pages behind the main screens.
    func testDetails() {
        launch(.landscapeLeft, .light)
        openDeck("Machine Learning")
        sheet("c-add-note", menu: "New Card…", item: nil)

        open("All Cards")
        openFirstCard()
        sheet("d-card-info", menu: "Card Actions", item: "Card Info…", close: "Done")
        sheet("e-change-deck", menu: "Card Actions", item: "Move to Deck…")
        editor()
        goBack()
        sheet("f-tags", menu: "More", item: "Tags…", close: "Done")
        sheet("g-filter", menu: "Filter", item: nil, close: "Done")

        open("Settings")
        shot("details-h-settings", settle: 2)
        for page in ["handwriting", "assistant", "review", "templates", "appearance", "safety", "sync", "backups", "storage", "help", "about"] {
            openSetting(page)
            shot("details-h-\(page)", settle: 2)
            guard page == "handwriting" else { continue }
            // One short page, and the rest behind it.
            XCTAssertTrue(app.switches["settings.finger"].firstMatch.exists)
            XCTAssertFalse(app.switches["settings.crossesOut"].firstMatch.exists)
            tap(app.buttons["handwriting.more"].firstMatch)
            XCTAssertTrue(app.switches["settings.crossesOut"].firstMatch.waitForExistence(timeout: 5))
            shot("details-i-writing-more", settle: 1)
            app.swipeUp()
            shot("details-i-writing-more-below", settle: 1)
            openSetting(page)
            tap(app.buttons["handwriting.readers"].firstMatch)
            shot("details-i-readers", settle: 1)
        }
    }

    /// What can be held or swiped has its three dots in sight.
    func testDots() {
        launch(.landscapeLeft, .light)
        tapBelow(app.buttons["home.more.Reinforcement Learning"].firstMatch)
        shot("dots-1-folder", settle: 1)
        // Beside the menu, and not on the clock of the iPad: that doesn't close it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)).tap()
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        openPageMenu("subjects.pages")
        let dots = app.buttons["pages.more.2"].firstMatch
        if dots.waitForExistence(timeout: 10) {
            shot("dots-2-pages", settle: 2)
            tap(dots)
            shot("dots-3-page", settle: 1)
        } else {
            XCTFail("No three dots at a page")
        }
    }

    /// Everything is backed up, and the cards go back to that day.
    func testBackups() {
        launch(.landscapeLeft, .light)
        openSetting("backups")
        shot("backups-1", settle: 1)
        tap(app.buttons["backups.now"].firstMatch)
        let row = app.buttons["backups.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "No backup was made")
        shot("backups-2-made", settle: 1)
        tap(row)
        shot("backups-3-ways", settle: 1)
        tap(app.buttons["Writing and Cards"].firstMatch)
        XCTAssertTrue(app.buttons["Everything is back as it was then."].firstMatch.waitForExistence(timeout: 30))
        shot("backups-4-back", settle: 1)
        // The cards are open again.
        openDeck("Machine Learning")
        shot("backups-5-cards", settle: 3)
        XCTAssertTrue(app.descendants(matching: .any)["deck.study"].firstMatch.waitForExistence(timeout: 10))
    }

    /// Many cards open as closed groups: first the group, then the card.
    @discardableResult
    private func openFirstCard() -> Bool {
        let group = app.buttons["browse.group"].firstMatch
        guard group.waitForExistence(timeout: 15) else { return false }
        for _ in 0..<2 {
            // The name of a group is a cell too.
            let cells = app.cells.allElementsBoundByIndex.prefix(8)
            if let card = cells.first(where: { $0.descendants(matching: .any).matching(identifier: "browse.group").count == 0 && $0.isHittable }) {
                card.tap()
                return true
            }
            group.tap()
            _ = app.cells.element(boundBy: 1).waitForExistence(timeout: 5)
        }
        return false
    }

    /// The first button of the page on top.
    private func goBack() {
        tap(app.navigationBars.buttons["Back"].firstMatch.exists
            ? app.navigationBars.buttons["Back"].firstMatch : app.navigationBars.buttons["All Cards"].firstMatch)
    }

    /// A card and its editor.
    /// A new formula opens with the paper for the pen.
    private func typesFormula() -> XCUIElement {
        tap(app.segmentedControls["formula.way"].buttons["Keys"].firstMatch)
        return app.textFields["formula.tex"].firstMatch
    }

    private func editor() {
        shot("editor-1-card", settle: 2)
        tap(app.buttons["card.edit"].firstMatch)
        XCTAssertTrue(app.buttons["editor.save"].firstMatch.waitForExistence(timeout: 10))
        shot("editor-2-edit", settle: 3)
        app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.1)).tap()
        tap(app.buttons["editor.formula"].firstMatch)
        let tex = typesFormula()
        XCTAssertTrue(tex.waitForExistence(timeout: 10))
        tex.typeText("x^2")
        shot("editor-3-formula", settle: 2)
        tap(app.buttons["formula.done"].firstMatch)
        tap(app.segmentedControls.buttons["Code"].firstMatch)
        shot("editor-4-code", settle: 2)
        tap(app.segmentedControls.buttons["Before"].firstMatch)
        shot("editor-5-before", settle: 2)
        tap(app.buttons["Cancel"].firstMatch)
        tap(app.buttons["Discard Changes"].firstMatch)
        tap(app.buttons["card.date"].firstMatch)
        shot("editor-6-date", settle: 2)
        tap(app.buttons["Cancel"].firstMatch)
    }

    /// The cards as a table, a few of them chosen, and a round with just these.
    func testTable() {
        launch(.landscapeLeft, .light)
        open("All Cards")
        openFirstCard()
        shot("table-1-card", settle: 2)
        goBack()
        let toggle = app.descendants(matching: .any)["browse.table"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.tap()
        shot("table-2", settle: 2)
        tap(app.buttons["Missed"].firstMatch)
        shot("table-3-sorted", settle: 2)

        tap(app.buttons["More"].firstMatch)
        tap(app.buttons["Select"].firstMatch)
        for index in 0..<3 { app.cells.element(boundBy: index).tap() }
        shot("table-4-chosen")
        tap(app.buttons["browse.studyThese"].firstMatch)
        shot("table-5-round", settle: 3)
        app.descendants(matching: .any)["browse.table"].firstMatch.tap()
    }

    /// A round of only some cards, which changes no dates.
    func testChooseWhatToStudy() {
        launch(.landscapeLeft, .light)
        openDeck("Machine Learning")
        shot("choice-1-deck", settle: 1)
        tap(app.buttons["deck.choose"].firstMatch)
        shot("choice-2-sheet", settle: 2)
        let parts = app.buttons.matching(identifier: "choice.part")
        if parts.firstMatch.exists { tapBelow(parts.firstMatch) }
        tapBelow(app.buttons["choice.order"].firstMatch)
        tap(app.buttons["Weakest first"].firstMatch)
        tapBelow(app.switches["choice.practise"].firstMatch)
        shot("choice-3-chosen", settle: 1)
        tap(app.buttons["choice.start"].firstMatch)
        let show = app.buttons["Show Answer"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 20), "The round did not open")
        tap(show)
        shot("choice-4-answer", settle: 2)
        tap(app.buttons["Close"].firstMatch)
        tap(app.buttons["More"].firstMatch)
        shot("choice-5-menu", settle: 1)
        tap(app.buttons["deck.reset"].firstMatch)
        shot("choice-6-zero", settle: 2)
        tap(app.buttons["Cancel"].firstMatch)
    }

    /// The three ways to plan a deck, and the changes to all its cards.
    func testTiming() {
        launch(.landscapeLeft, .light)
        openDeck("Machine Learning")
        openPart("timing")
        shot("timing-1-automatic", settle: 2)
        tap(app.buttons["timing.way.exam"].firstMatch)
        shot("timing-2-exam")
        tap(app.buttons["timing.way.own"].firstMatch)
        shot("timing-3-own")
        tap(app.buttons["timing.add"].firstMatch)
        shot("timing-4-own-changed")

        // What is not saved is still there after a look at another part.
        openPart("progress")
        shot("timing-5-progress", settle: 2)
        openPart("timing")
        let save = app.buttons["timing.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        tap(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        shot("timing-6-saved")

        openPart("progress")
        tap(app.buttons["progress.reset"].firstMatch)
        shot("timing-7-reset", settle: 2)
        let reset = app.buttons["progress.reset.confirm"].firstMatch
        for _ in 0..<4 where !(reset.exists && reset.isHittable) { app.swipeUp() }
        tap(reset)
        let undo = app.buttons["toast.undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        shot("timing-8-undo")
        tap(undo)
        XCTAssertTrue(undo.waitForNonExistence(timeout: 10))
    }

    /// The button is at the end of the page.
    private func openAllOptions() {
        let all = app.buttons["timing.allOptions"].firstMatch
        XCTAssertTrue(app.buttons["timing.way.own"].firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<6 where !(all.exists && all.isHittable) { app.swipeUp() }
        tap(all)
    }

    /// What is changed on an inner page of the options is still there after
    /// going back and in again.
    func testDeckOptionsKeepChanges() {
        launch(.portrait, .light)
        openDeck("Machine Learning")
        openPart("timing")
        openAllOptions()
        let page = app.buttons["Sister Cards"].firstMatch
        XCTAssertTrue(app.buttons["Save"].firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<8 where !(page.exists && page.isHittable) { app.swipeUp() }
        tap(page)

        let toggle = app.switches.firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        let before = toggle.value as? String
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let after = app.switches.firstMatch.value as? String
        XCTAssertNotEqual(before, after)
        tap(app.navigationBars["Sister Cards"].buttons.firstMatch)
        tap(page)
        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.switches.firstMatch.value as? String, after)
        shot("options-kept")
    }

    /// The open folder gets the deck of the demo collection.
    private func giveCards(photo: String? = nil) {
        tap(app.segmentedControls.buttons["Cards"].firstMatch)
        if let photo { shot(photo) }
        // An earlier tour may have chosen one.
        if app.buttons["Choose Deck…"].firstMatch.waitForExistence(timeout: 3) {
            tap(app.buttons["Choose Deck…"].firstMatch)
            tap(app.buttons["Machine Learning"].firstMatch)
        }
    }

    /// Writes on a slide, circles its formula and writes the derivation.
    func testSubjects() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        shot("subjects-1-home", settle: 2)
        open("Reinforcement Learning")
        shot("subjects-2-folder")
        giveCards(photo: "subjects-2b-no-cards")
        shot("subjects-2c-cards", settle: 2)
        tap(app.segmentedControls.buttons["Files"].firstMatch)
        openFile("Policy Gradients")
        let pages = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        write(on: pages, from: 0.62, to: 0.82)
        shot("subjects-3-slides", settle: 2)

        // Printed words only: the tours before this one wrote on the same page.
        lasso(from: CGVector(dx: 0.08, dy: 0.44), to: CGVector(dx: 0.28, dy: 0.5))
        shot("subjects-4b-loop-menu")
        tap(app.buttons["subjects.piece.more"].firstMatch)
        shot("subjects-4c-loop-more")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.9)).tap()
        // The touch closed the short list, or everything.
        if !app.buttons["subjects.piece.more"].firstMatch.waitForExistence(timeout: 2) {
            lasso(from: CGVector(dx: 0.08, dy: 0.44), to: CGVector(dx: 0.28, dy: 0.5))
        }
        tap(app.buttons["subjects.piece.more"].firstMatch)
        tap(app.buttons["subjects.piece.write"].firstMatch)
        let paper = app.scrollViews["subjects.paper"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 10))
        write(on: paper, from: 0.1, to: 0.7)
        shot("subjects-5-derivation", settle: 2)
        tap(app.buttons["Side Page Options"].firstMatch)
        tap(app.buttons["subjects.derivation.typed"].firstMatch)
        shot("subjects-5b-derivation-typed", settle: 8)
        tap(app.buttons["subjects.derivation.ink"].firstMatch)
        tap(app.buttons["subjects.derivation.test"].firstMatch)
        write(on: app.scrollViews["subjects.paper"].firstMatch, from: 0.1, to: 0.5)
        shot("subjects-6-test")
        tap(app.buttons["subjects.derivation.compare"].firstMatch)
        shot("subjects-7-compare")
        XCUIDevice.shared.orientation = .portrait
        shot("subjects-8-portrait", settle: 2)
        tap(app.buttons["subjects.derivation.close"].firstMatch)

        // A loop becomes a card.
        XCUIDevice.shared.orientation = .landscapeLeft
        // Printed words only, as above.
        lasso(from: CGVector(dx: 0.08, dy: 0.385), to: CGVector(dx: 0.4, dy: 0.425))
        shot("subjects-7a-second-loop", settle: 1)
        tap(app.buttons["subjects.piece.card"].firstMatch)
        tap(app.segmentedControls.buttons["Type"].firstMatch)
        let answer = app.descendants(matching: .any)["subjects.card.answer"].firstMatch
        tap(answer)
        answer.typeText("Because of the log trick")
        shot("subjects-7b-new-card", settle: 2)
        let add = app.buttons["subjects.card.add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5) && add.isEnabled)
        tap(add)
        shot("subjects-7c-card-added", settle: 0.5)

        // A cover hides only in Test. Printed words again: with writing in it,
        // the loop takes the writing.
        lasso(from: CGVector(dx: 0.08, dy: 0.385), to: CGVector(dx: 0.4, dy: 0.425))
        tap(app.buttons["subjects.piece.cover"].firstMatch)
        tap(app.segmentedControls.buttons["Test"].firstMatch)
        shot("subjects-7d-covered", settle: 4)
        tap(app.buttons["subjects.cover"].firstMatch)
        shot("subjects-7e-shown")
        tap(app.segmentedControls.buttons["Write"].firstMatch)
        XCUIDevice.shared.orientation = .portrait
        tap(app.buttons["subjects.document.menu"].firstMatch)
        shot("subjects-9-menu")
        tap(app.buttons["subjects.pages"].firstMatch)
        shot("subjects-10-pages", settle: 2)
        print(app.debugDescription)
    }

    /// Makes a notebook, changes its paper and moves its pages.
    func testNotebook() {
        launch(.portrait, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Notebook…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("My Proofs")
        shot("notebook-1-new", settle: 2)
        name.typeText("\n")

        let pages = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        write(on: pages, from: 0.15, to: 0.7)
        shot("notebook-2-write", settle: 2)
        tap(app.buttons["document.page"].firstMatch)
        shot("notebook-3-page")
        tap(app.buttons["notebook.newPage"].firstMatch)

        tap(app.buttons["document.page"].firstMatch)
        tap(app.buttons["notebook.paper"].firstMatch)
        tap(app.buttons["paper.colour.FFF8E7"].firstMatch)
        tap(app.buttons["paper.pattern.squares"].firstMatch)
        shot("notebook-5-paper", settle: 2)
        tap(app.segmentedControls.buttons["Templates"].firstMatch)
        tap(app.buttons["paper.template.cornell"].firstMatch)
        shot("notebook-6-templates", settle: 2)
        tap(app.buttons["paper.template.add"].firstMatch)
        shot("notebook-7-cornell", settle: 2)

        tap(app.buttons["subjects.document.menu"].firstMatch)
        tap(app.buttons["subjects.pages"].firstMatch)
        shot("notebook-8-pages", settle: 2)
        tap(app.buttons["pages.select"].firstMatch)
        tap(app.buttons["pages.page.2"].firstMatch)
        shot("notebook-9-select")
        tap(app.buttons["Delete"].firstMatch)
        shot("notebook-10-deleted")
        tap(app.buttons["toast.undo"].firstMatch)
        XCTAssertTrue(app.buttons["pages.page.3"].firstMatch.waitForExistence(timeout: 10))
        tapFront("Close")
        tapFront("Close")
        shot("notebook-11-folder", settle: 2)
    }

    /// Puts words, a sticky note and a formula on a page, and a piece of a
    /// slide that knows where it is from.
    func testThingsOnAPage() {
        launch(.portrait, .light)
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Notebook…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Things\n")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))

        tap(app.buttons["notebook.add"].firstMatch)
        shot("items-1-add")
        tap(app.buttons["subjects.add.text"].firstMatch)
        let text = app.textViews["subjects.item.text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        tap(app.buttons["Heading"].firstMatch)
        text.typeText("Why a baseline?\n")
        tap(app.buttons["List"].firstMatch)
        text.typeText("Less variance\nNo bias\n\nIt only needs the state.")
        shot("items-2-typing", settle: 2)
        tap(app.buttons["subjects.item.done"].firstMatch)
        shot("items-3-text", settle: 2)

        tap(app.buttons["notebook.add"].firstMatch)
        tap(app.buttons["subjects.add.note"].firstMatch)
        // Someone types in it at once. The pencil would write on it.
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.typeText("Ask in the exercise")
        tap(app.buttons["subjects.item.done"].firstMatch)

        tap(app.buttons["notebook.add"].firstMatch)
        tap(app.buttons["subjects.add.formula"].firstMatch)
        let tex = typesFormula()
        XCTAssertTrue(tex.waitForExistence(timeout: 10))
        tex.typeText("\\nabla_\\theta J(\\theta) = E[G_t \\nabla_\\theta \\log \\pi_\\theta(a|s)]")
        shot("items-4-formula", settle: 3)
        tap(app.buttons["formula.save"].firstMatch)
        XCTAssertTrue(app.otherElements["subjects.item.frame"].firstMatch.waitForExistence(timeout: 10))
        shot("items-5-page", settle: 2)
        // The frame takes no touch: the page below it knows what is chosen.
        app.otherElements["subjects.item.frame"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        shot("items-6-menu", settle: 2)
    }

    /// The window for a formula: the paper takes the pens, Undo and the eraser,
    /// and the formula is read again after each of them.
    func testFormulaWindow() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Notebook…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Returns\n")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        tap(app.buttons["notebook.add"].firstMatch)
        tap(app.buttons["subjects.add.formula"].firstMatch)
        tap(app.segmentedControls["formula.way"].buttons["By Hand"].firstMatch)
        let paper = app.scrollViews["handwriting.paper"].firstMatch, hint = app.staticTexts["Write your formula here"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 10))
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        shot("window-1-empty", settle: 2)
        func line(_ from: (Double, Double), _ to: (Double, Double)) {
            let start = paper.coordinate(withNormalizedOffset: CGVector(dx: from.0, dy: from.1))
            start.press(forDuration: 0, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: to.0, dy: to.1)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        /// The bar of the page is still there, below the window.
        func pens(_ id: String) -> XCUIElement? { app.buttons.matching(identifier: id).allElementsBoundByIndex.last { $0.isHittable } }
        // "x + 1"
        line((0.10, 0.35), (0.16, 0.60))
        line((0.16, 0.35), (0.10, 0.60))
        line((0.22, 0.48), (0.28, 0.48))
        line((0.25, 0.38), (0.25, 0.58))
        line((0.35, 0.32), (0.35, 0.62))
        XCTAssertFalse(hint.exists)
        shot("window-2-written", settle: 8)
        for _ in 0..<5 { pens("pens.undo")?.tap() }
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "Undo takes back every line")
        shot("window-3-undone", settle: 2)
        pens("pens.redo")?.tap()
        XCTAssertTrue(hint.waitForNonExistence(timeout: 5))
        for _ in 0..<4 { pens("pens.redo")?.tap() }
        shot("window-4-again", settle: 8)
        guard app.buttons["formula.save"].firstMatch.isEnabled else { return XCTFail("The writing was not read") }
        tap(app.buttons["formula.save"].firstMatch)
        XCTAssertTrue(app.otherElements["subjects.item.frame"].firstMatch.waitForExistence(timeout: 10))
        shot("window-5-page", settle: 2)
    }

    /// An equation on a page: how it is read comes below it, a sign is changed,
    /// and only then it becomes type.
    func testEquationPreview() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>", "-handwriting.whileWriting", "<true/>", "-handwriting.wait", "75"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Notebook…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Preview\n")
        let paper = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 15))
        func line(_ from: (Double, Double), _ to: (Double, Double)) {
            paper.coordinate(withNormalizedOffset: CGVector(dx: from.0, dy: from.1)).press(
                forDuration: 0, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: to.0, dy: to.1)), withVelocity: .fast, thenHoldForDuration: 0
            )
        }
        // "x + 1 = 7"
        line((0.20, 0.25), (0.23, 0.31))
        line((0.23, 0.25), (0.20, 0.31))
        line((0.26, 0.28), (0.29, 0.28))
        line((0.275, 0.26), (0.275, 0.30))
        line((0.32, 0.25), (0.32, 0.31))
        line((0.35, 0.27), (0.38, 0.27))
        line((0.35, 0.29), (0.38, 0.29))
        line((0.41, 0.25), (0.435, 0.25))
        line((0.435, 0.25), (0.415, 0.31))
        let formula = app.images["preview.formula"].firstMatch
        // A slow Mac needs twenty seconds to read it for the first time.
        XCTAssertTrue(formula.waitForExistence(timeout: 90), "What was read is below the writing")
        shot("preview-1-read", settle: 0)
        formula.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5)).tap()
        let choices = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'preview.choice.'"))
        XCTAssertTrue(choices.firstMatch.waitForExistence(timeout: 5), "A tap on a sign shows what else it could be")
        shot("preview-2-choices", settle: 8)
        XCTAssertTrue(formula.exists, "It waits for as long as someone chooses")
        choices.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(choices.firstMatch.waitForNonExistence(timeout: 5))
        shot("preview-3-chosen", settle: 0)
        XCTAssertTrue(formula.waitForNonExistence(timeout: 120), "Then it becomes type")
        // The computer of the tests always answers "G_t". That can't be all of
        // this ink, so what the iPad read stays.
        XCTAssertTrue(app.descendants(matching: .any)["subjects.item"].firstMatch.waitForExistence(timeout: 10), "It is still handwriting")
        shot("preview-4-type", settle: 2)
    }

    func testBoard() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        XCTAssertTrue(app.buttons["New Map…"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["New Board…"].firstMatch.exists, "A map does the same")
        shot("board-1-add", settle: 1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        openFile("Ideas for the exam")
        let board = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 15))
        write(on: board, from: 0.1, to: 0.4)
        tap(app.buttons["notebook.add"].firstMatch)
        shot("board-2-add")
        tap(app.buttons["subjects.add.note"].firstMatch)
        let text = app.textViews["subjects.item.text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.typeText("ask: why is the variance so high?")
        tap(app.buttons["subjects.item.done"].firstMatch)
        shot("board-3-note", settle: 2)
        tap(app.buttons["Smaller"].firstMatch)
        shot("board-4-smaller", settle: 2)
        tap(app.buttons["board.zoom"].firstMatch)
        tap(app.buttons["board.zoom.all"].firstMatch)
        shot("board-5-everything", settle: 2)
        tap(app.buttons["subjects.document.menu"].firstMatch)
        shot("board-6-menu")
        tap(app.buttons["board.contents"].firstMatch)
        shot("board-7-find", settle: 2)
        tapLast("Close")
        tapFront("Close")
        shot("board-8-folder", settle: 2)
    }

    /// Makes a map of a lecture from its slides, and shows it in all ways.
    func testMap() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Map…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Policy Gradient")
        shot("map-1-new", settle: 2)
        name.typeText("\n")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        for word in ["REINFORCE", "Baseline", "Actor-Critic"] {
            newBox(word)
            // A tap on the empty paper lets go of it.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.85)).tap()
        }
        shot("map-2-boxes", settle: 2)
        touch(box: "Baseline")
        XCTAssertTrue(menuItem("Connect").exists)
        shot("map-2-menu", settle: 1)
        tap(menuItem("Look"))
        shot("map-2-look", settle: 1)
        tap(menuItem("Colour"))
        shot("map-2-colours", settle: 1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.85)).tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.85)).tap()
        touch(box: "Policy Gradient")
        tap(menuItem("Look"))
        tap(menuItem("Shape"))
        shot("map-2-shapes", settle: 1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.85)).tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.85)).tap()
        // A second one like it, and back again.
        touch(box: "Baseline")
        tap(menuItem("More"))
        shot("map-2-more", settle: 1)
        tap(menuItem("Duplicate"))
        shot("map-2-duplicate", settle: 2)
        tap(app.buttons["pens.undo"].firstMatch)
        shot("map-2-undone", settle: 2)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.85)).tap()
        tap(app.buttons["pens.more"].firstMatch)
        shot("map-2-pens-menu", settle: 1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
        tap(app.buttons["subjects.document.menu"].firstMatch)
        shot("map-3-menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
        for way in ["List", "Wall", "Map"] {
            // The list and the wall have the same choice above them.
            if way == "List" { openPageMenu(way, inLook: true) } else { tap(app.segmentedControls["map.style"].buttons[way].firstMatch) }
            shot("map-4-\(way.lowercased())", settle: 2)
        }
        for panel in ["map.shape", "map.look"] {
            openPageMenu(panel, inLook: true)
            shot(panel.replacingOccurrences(of: ".", with: "-"), settle: 2)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
        }
        tap(app.segmentedControls.buttons["Test"].firstMatch)
        shot("map-5-test", settle: 2)
        // Someone who only reads moves nothing, and has no bar for a box.
        tap(app.segmentedControls["subjects.mode"].firstMatch.buttons["Read"].firstMatch)
        touch(box: "Baseline")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
        XCTAssertFalse(app.buttons["beside.Look"].firstMatch.exists, "Nothing changes while someone reads")
        shot("map-6-read", settle: 1)
        tap(app.segmentedControls["subjects.mode"].firstMatch.buttons["Write"].firstMatch)
        shot("map-7-back", settle: 2)
    }

    /// Makes a map, draws two of its three boxes again on empty paper, and
    /// compares.
    func testMapFromMemory() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Map…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Value Functions\n")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        let paper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.85))
        for word in ["Bellman", "Advantage", "Discount"] {
            newBox(word)
            paper.tap()
        }
        tap(app.segmentedControls.buttons["Test"].firstMatch)
        shot("memory-1-offer", settle: 2)
        tap(app.buttons["map.test.draw"].firstMatch)
        XCTAssertTrue(app.buttons["memory.compare"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["memory.compare"].firstMatch.isEnabled, "There is nothing to compare yet")
        shot("memory-2-empty", settle: 2)
        for word in ["Bellman", "Discount"] {
            newBox(word)
            paper.tap()
        }
        shot("memory-3-drawn", settle: 1)
        tap(app.buttons["memory.compare"].firstMatch)
        let result = app.staticTexts["memory.result"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 30))
        XCTAssertTrue(result.label.hasPrefix("2 of 3"), result.label)
        shot("memory-4-compared", settle: 2)
        tap(app.buttons["memory.list"].firstMatch)
        shot("memory-5-list", settle: 1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        tap(app.buttons["memory.done"].firstMatch)
        shot("memory-6-keep", settle: 1)
        tap(app.buttons["Don't Keep It"].firstMatch)
        XCTAssertTrue(app.buttons["subjects.document.menu"].firstMatch.waitForExistence(timeout: 10))
        shot("memory-7-back", settle: 1)
    }

    /// From the "+" of the pens, with its name typed.
    private func newBox(_ name: String) {
        tap(app.buttons["notebook.add"].firstMatch)
        XCTAssertTrue(app.buttons["map.new"].firstMatch.waitForExistence(timeout: 10))
        noKeyboard("over the menu before \(name)")
        tap(app.buttons["map.new"].firstMatch)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "No keyboard for \(name)")
        app.typeText(name + "\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "The keyboard stays after \(name)")
    }

    private func box(_ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "map.box").matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }

    /// Its upper edge: what is in it can have a use of its own.
    private func touch(box name: String) {
        XCTAssertTrue(box(name).waitForExistence(timeout: 10), "No box \(name)")
        box(name).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0)).withOffset(CGVector(dx: 0, dy: 12)).tap()
    }

    /// Something of the menu beside a thing on the paper.
    private func menuItem(_ label: String) -> XCUIElement {
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label))
        let end = Date(timeIntervalSinceNow: 8)
        repeat {
            for one in [app.buttons["beside.\(label)"].firstMatch, app.menuItems[label].firstMatch, all.allElementsBoundByIndex.last(where: \.isHittable)].compactMap(\.self) where one.exists && one.isHittable {
                return one
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
        } while Date.now < end
        return app.menuItems[label].firstMatch
    }

    /// Plans a lecture over several days, does the first part, and makes a day
    /// free.
    func testTrash() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        tap(app.buttons["home.quick"].firstMatch)
        let paper = app.scrollViews["subjects.paper"].firstMatch
        if paper.waitForExistence(timeout: 5) {
            let start = paper.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2))
            start.press(forDuration: 0.05, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3)))
        }
        tap(app.buttons["quick.done"].firstMatch)
        open("Not Sorted")
        let note = app.buttons["quick.note"].firstMatch
        guard note.waitForExistence(timeout: 5) else { return }
        // What a held finger offers is behind the three dots too.
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'More for'")).firstMatch)
        shot("trash-0-dots", settle: 1)
        tap(app.buttons["Delete"].firstMatch)
        shot("trash-1-undo")
        open("Trash")
        shot("trash-2-list", settle: 2)
        tap(app.buttons["trash.empty"].firstMatch)
        shot("trash-3-question")
    }

    /// A sheet of the folder with the clock, and then beside its solution.
    func testExamSheet() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        // New cards need one.
        chooseDeck()
        tap(app.buttons["Practice"].firstMatch)
        shot("exam-1-practice", settle: 3)
        tap(app.buttons["practice.sheets"].firstMatch)
        shot("exam-1b-sheets", settle: 2)
        let sheet = app.buttons.matching(identifier: "practice.sheet").containing(.staticText, identifier: "Exam Winter").firstMatch
        if !sheet.waitForExistence(timeout: 3) { app.swipeUp() }
        tap(sheet)
        shot("exam-2-start", settle: 3)
        tap(app.buttons["exam.start"].firstMatch)
        shot("exam-3-writing", settle: 4)
        // The exam on the left, and on the right the sheet for the answers.
        let papers = app.scrollViews.matching(identifier: "subjects.document")
        XCTAssertEqual(papers.count, 2)
        write(on: papers.element(boundBy: 1), from: 0.2, to: 0.7)
        shot("exam-3b-answer", settle: 1)
        tap(app.buttons["exam.questions"].firstMatch)
        shot("exam-4-menu")
        tap(app.buttons["Question 3, 6 points"].firstMatch)
        shot("exam-4b-question", settle: 2)
        tap(app.buttons["exam.handIn"].firstMatch)
        shot("exam-5-question")
        tapLast("Hand In")
        shot("exam-6-check", settle: 4)
        tap(app.segmentedControls["exam.own"].firstMatch.buttons.element(boundBy: 1))
        shot("exam-6b-questions", settle: 2)
        // A question that was missed becomes a card, with the solution as its
        // answer.
        lasso(from: CGVector(dx: 0.1, dy: 0.2), to: CGVector(dx: 0.9, dy: 0.4))
        shot("exam-6c-piece", settle: 1)
        tap(app.buttons["subjects.piece.card"].firstMatch)
        tap(app.buttons["subjects.card.circle"].firstMatch)
        shot("exam-6d-circle", settle: 1)
        drawLoop(from: CGVector(dx: 0.1, dy: 0.2), to: CGVector(dx: 0.9, dy: 0.5), side: 1)
        XCTAssertTrue(app.buttons["subjects.card.add"].firstMatch.waitForExistence(timeout: 10))
        shot("exam-6e-card", settle: 2)
        tap(app.buttons["subjects.card.add"].firstMatch)
        shot("exam-6f-added", settle: 1)
        tap(app.segmentedControls["exam.own"].firstMatch.buttons.element(boundBy: 0))
        tap(app.buttons["exam.points.all"].firstMatch)
        tap(app.buttons["Next Question"].firstMatch)
        tap(app.buttons["exam.points.none"].firstMatch)
        // Two loops make a card of what was missed.
        tap(app.buttons["exam.card"].firstMatch)
        shot("exam-6g-question", settle: 1)
        drawLoop(from: CGVector(dx: 0.1, dy: 0.2), to: CGVector(dx: 0.9, dy: 0.4), side: 0)
        shot("exam-6h-answer", settle: 1)
        drawLoop(from: CGVector(dx: 0.1, dy: 0.3), to: CGVector(dx: 0.9, dy: 0.5), side: 1)
        XCTAssertTrue(app.buttons["subjects.card.add"].firstMatch.waitForExistence(timeout: 10))
        shot("exam-6i-card", settle: 2)
        tap(app.buttons["Cancel"].firstMatch)
        tap(app.buttons["exam.points.list"].firstMatch)
        shot("exam-7-points", settle: 2)
        tapLast("Done")
        tap(app.buttons["exam.done"].firstMatch)
        shot("exam-8-practice", settle: 3)
        goBack(to: "Reinforcement Learning")
        XCTAssertTrue(app.buttons["practice.sheets"].firstMatch.waitForExistence(timeout: 10))
        shot("exam-9-so-far", settle: 2)
    }

    /// The same thing from several old exams, one exercise after the other.
    func testExercisesByTopic() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["Practice"].firstMatch)
        tap(app.buttons["practice.sheets"].firstMatch)
        let ways = app.segmentedControls["practice.by"].firstMatch
        XCTAssertTrue(ways.waitForExistence(timeout: 15))
        tap(ways.buttons.element(boundBy: 1))
        shot("topics-1-all", settle: 2)
        tap(app.buttons.matching(identifier: "practice.topic").element(boundBy: 1))
        shot("topics-2-one", settle: 2)
        tap(app.buttons.matching(identifier: "practice.exercise").element(boundBy: 0))
        shot("topics-3-writing", settle: 4)
        write(on: app.scrollViews["subjects.document"].firstMatch, from: 0.2, to: 0.7)
        tap(app.buttons["exam.handIn"].firstMatch)
        shot("topics-4-compare", settle: 4)
        tap(app.buttons["exam.points.none"].firstMatch)
        tap(app.buttons["exam.done"].firstMatch)
        shot("topics-5-after", settle: 3)
        XCTAssertEqual(app.buttons.matching(identifier: "practice.exercise").count, 2)
    }

    /// One lecture: its video, its cards and its exercises are in one place,
    /// from the folder and from the open lecture.
    func testStudyLecture() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        chooseDeck()
        XCTAssertTrue(app.buttons["file.study.Policy Gradients"].firstMatch.waitForExistence(timeout: 15))
        shot("lecture-1-folder", settle: 1)
        tap(app.buttons["file.study.Policy Gradients"].firstMatch)
        XCTAssertTrue(app.buttons["lecture.read"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["lecture.topic"].firstMatch.waitForExistence(timeout: 20))
        shot("lecture-2-all", settle: 2)
        tap(app.buttons["lecture.topic"].firstMatch)
        shot("lecture-3-exercises", settle: 1)
        goBack(to: "Policy Gradients")
        tap(app.buttons["lecture.read"].firstMatch)
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        shot("lecture-4-open", settle: 1)
        tap(app.buttons["subjects.studyLecture"].firstMatch)
        shot("lecture-5-over-it", settle: 3)
        tap(app.buttons["lecture.topic"].firstMatch)
        tap(app.buttons["practice.exercise"].firstMatch)
        shot("lecture-6-exercise", settle: 4)
        XCTAssertTrue(app.buttons["exam.handIn"].firstMatch.waitForExistence(timeout: 15))
    }

    /// The way back can have the name of the page before.
    private func goBack(to name: String) {
        let ways = ["Back", "BackButton", name].map { app.navigationBars.buttons[$0].firstMatch }
        tap(ways.first { $0.exists && $0.isHittable } ?? ways[0])
    }

    /// Hints, why a card comes, what was written before, and a card that was
    /// missed often.
    func testStudyHelp() {
        launch(.landscapeLeft, .light, extra: ["-review_pref_ink_allows_finger", "<true/>"])
        openDeck("Robotics")
        tap(app.buttons["deck.study"].firstMatch)
        let hint = app.buttons["review.hint"].firstMatch
        XCTAssertTrue(app.buttons["Show Answer"].firstMatch.waitForExistence(timeout: 20))
        // Only an answer in steps has hints, and the order changes.
        for _ in 0..<18 where !hint.waitForExistence(timeout: 1.5) {
            tap(app.buttons["Show Answer"].firstMatch)
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Good'")).firstMatch)
            _ = app.buttons["Show Answer"].firstMatch.waitForExistence(timeout: 10)
        }
        XCTAssertTrue(hint.exists)
        tap(hint)
        shot("help-1-hint", settle: 3)
        tap(app.buttons["review.hint.next"].firstMatch)
        shot("help-2-next-hint", settle: 2)
        let page = app.descendants(matching: .any)["review.ink.card"].firstMatch
        if page.waitForExistence(timeout: 5) { write(on: page, from: 0.1, to: 0.5) }
        tap(app.buttons["Show Answer"].firstMatch)
        shot("help-3-answer", settle: 3)
        tap(app.buttons["Card actions"].firstMatch)
        shot("help-4-menu")
        tap(app.buttons["Why This Card Now?"].firstMatch)
        shot("help-5-why-now", settle: 3)
        tap(app.buttons["Done"].firstMatch)
        tap(app.buttons["Card actions"].firstMatch)
        tap(app.buttons["review.compare"].firstMatch)
        shot("help-6-over-the-answer", settle: 4)
        tap(app.buttons["Done"].firstMatch)

        // It was missed three times before.
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Again'")).firstMatch)
        shot("help-7-missed", settle: 3)
        tap(app.buttons["missed.goOn"].firstMatch)
        tap(app.buttons["Undo"].firstMatch)
        shot("help-8-undone", settle: 3)
        tap(app.buttons["Show Answer"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hard'")).firstMatch)
        shot("help-9-next", settle: 3)
    }

    /// Words in a colour, and where they are found again.
    func testHighlights() {
        launch(.landscapeLeft, .light)
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        let pages = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        tap(app.segmentedControls.buttons["Read"].firstMatch)
        // "probability to every action." on the first page. The page is as
        // wide as the screen, without its gaps.
        let word = pages.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: pages.frame.width * 0.45, dy: pages.frame.width * 0.245))
        word.press(forDuration: 0.7, thenDragTo: word.withOffset(CGVector(dx: pages.frame.width * 0.19, dy: 0)))
        shot("highlight-1-words", settle: 2)
        tap(app.buttons["subjects.tint.yellow"].firstMatch)
        shot("highlight-2-yellow", settle: 2)
        // A finger draws a box from an empty spot.
        hold(from: CGVector(dx: 0.08, dy: 0.3), to: CGVector(dx: 0.6, dy: 0.45))
        shot("highlight-3-loop", settle: 2)
        tap(app.buttons["subjects.tint.green"].firstMatch)
        shot("highlight-4-green", settle: 2)
        word.withOffset(CGVector(dx: 20, dy: 0)).tap()
        shot("highlight-5-tapped", settle: 2)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.95)).tap()
        tap(app.buttons["subjects.document.menu"].firstMatch)
        tap(app.buttons["subjects.pages"].firstMatch)
        tap(app.segmentedControls.buttons["Highlights"].firstMatch)
        shot("highlight-6-list", settle: 3)
        tapLast("Close")
        tapFront("Close")
        tapBelow(app.buttons["subjects.marks"].firstMatch)
        shot("highlight-7-folder", settle: 3)
    }

    /// A handout with a password, and then its pages at night.
    func testPasswordAndSlideColours() {
        launch(.landscapeLeft, .light)
        open("Statistics")
        openFile("Handout")
        let field = app.secureTextFields["password.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        shot("password-1-asks", settle: 2)
        field.typeText("median\n")
        XCTAssertTrue(app.staticTexts["That is not the password. Look at capital letters too."].firstMatch.waitForExistence(timeout: 5))
        shot("password-2-wrong")
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "mean\n")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        shot("password-3-open", settle: 2)
        for (name, label) in [("warm", "Warm"), ("night", "Night")] {
            pageColour(label, shows: name == "warm" ? "colour-1-menu" : nil)
            shot("colour-2-\(name)", settle: 2)
        }
        // Only this one stays dark then.
        tap(app.buttons["subjects.document.menu"].firstMatch)
        tap(app.buttons["document.colour"].firstMatch)
        shot("colour-3-menu-at-night")
        tap(app.descendants(matching: .any)["document.colour.own"].firstMatch)
        tapFront("Close")
        shot("colour-4-app-is-light", settle: 2)
        openFile("Handout")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        shot("colour-5-still-dark", settle: 2)
        // The app is light, so the page is white again.
        pageColour("Like the App")
        shot("colour-6-like-the-app", settle: 2)
        tapFront("Close")
        // The app knows the password now.
        openFile("Handout")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
    }

    private func pageColour(_ label: String, shows picture: String? = nil) {
        tap(app.buttons["subjects.document.menu"].firstMatch)
        tap(app.buttons["document.colour"].firstMatch)
        if let picture { shot(picture) }
        tap(app.buttons[label].firstMatch)
    }

    /// Slides, own pages and a map at night while the app itself is light.
    func testEverythingAtNight() {
        // Only for this start, so that the other tours are as bright as before.
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>", "-subjects.slideColour", "night"])
        open("Reinforcement Learning")
        shot("night-1-folder")
        openFile("Policy Gradients")
        let pages = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        write(on: pages, from: 0.62, to: 0.82)
        shot("night-2-slides", settle: 2)
        tapFront("Close")
        openFile("Ideas for the exam")
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        write(on: pages, from: 0.1, to: 0.4)
        tap(app.buttons["notebook.add"].firstMatch)
        shot("night-3-board-add")
        tap(app.buttons["subjects.add.note"].firstMatch)
        let text = app.textViews["subjects.item.text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        text.typeText("Words on a yellow note")
        tap(app.buttons["subjects.item.done"].firstMatch)
        shot("night-4-board", settle: 2)
        tapFront("Close")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Map…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Night\n")
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        for word in ["Stars", "Moon"] {
            newBox(word)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.85)).tap()
        }
        shot("night-5-map", settle: 2)
        touch(box: "Moon")
        tap(menuItem("Open"))
        shot("night-6-box", settle: 2)
        tap(app.buttons["map.box.done"].firstMatch)
        tapFront("Close")
        shot("night-7-folder-is-light", settle: 2)
    }

    /// Corrected slides came: what is different, and the writing goes along.
    func testNewVersion() {
        launch(.landscapeLeft, .light)
        open("Statistics")
        shot("version-1-question", settle: 2)
        openFile("Lecture 3")
        let pages = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        tap(app.segmentedControls.buttons["Read"].firstMatch)
        let word = pages.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: pages.frame.width * 0.45, dy: pages.frame.width * 0.245))
        word.press(forDuration: 0.7, thenDragTo: word.withOffset(CGVector(dx: pages.frame.width * 0.19, dy: 0)))
        tap(app.buttons["subjects.tint.yellow"].firstMatch)
        // Something on a page that changed, too.
        pages.swipeUp()
        pages.swipeUp()
        hold(from: CGVector(dx: 0.2, dy: 0.4), to: CGVector(dx: 0.7, dy: 0.6))
        tap(app.buttons["subjects.tint.green"].firstMatch)
        shot("version-2-marked", settle: 1)
        tapFront("Close")
        tap(app.buttons["subjects.compareVersions"].firstMatch)
        XCTAssertTrue(app.buttons["version.page"].firstMatch.waitForExistence(timeout: 20))
        shot("version-3-overview", settle: 1)
        tap(app.buttons["version.page"].firstMatch)
        shot("version-4-pages", settle: 3)
        tap(app.navigationBars.buttons.firstMatch)
        tap(app.buttons["version.use"].firstMatch)
        XCTAssertTrue(app.buttons["subjects.compareVersions"].firstMatch.waitForNonExistence(timeout: 20))
        shot("version-5-done", settle: 2)
        tapBelow(app.buttons["subjects.oldVersions"].firstMatch)
        shot("version-6-old", settle: 1)
        openFile("Lecture 3 (corrected)")
        shot("version-7-new", settle: 3)
    }

    /// The recording of a lecture beside its slides.
    /// The slides, and a notebook beside them with the same pens.
    func testSpaceForNotes() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        let pages = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        // Earlier tours may leave the lecture on another page. A finger can
        // draw in Write mode, so use the page picker to start on page one.
        openPageMenu("subjects.pages")
        tap(app.buttons["pages.page.1"].firstMatch)
        let first = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Page 1 of '")).firstMatch
        guard first.waitForExistence(timeout: 10) else {
            XCTFail("The notes tour must start on page one")
            return
        }
        tap(app.segmentedControls["subjects.mode"].firstMatch.buttons.element(boundBy: 1))
        tap(app.buttons["document.page"].firstMatch)
        shot("space-1-menu")
        tap(app.buttons["page.space.right"].firstMatch)
        let right = app.descendants(matching: .any)["space.right"].firstMatch
        XCTAssertTrue(right.waitForExistence(timeout: 10))
        shot("space-2-right", settle: 2)
        write(on: pages, from: 0.72, to: 0.95)
        shot("space-3-written", settle: 2)
        // Wider by hand, with everything on it.
        let before = right.frame.midX, middle = CGVector(dx: 0.5, dy: 0.5)
        right.coordinate(withNormalizedOffset: middle)
            .press(forDuration: 0.1, thenDragTo: right.coordinate(withNormalizedOffset: middle).withOffset(CGVector(dx: -160, dy: 0)))
        shot("space-4-wider", settle: 2)
        // It goes in steps, so it ends up to half a step from the finger.
        XCTAssertEqual(right.frame.midX, before - 160, accuracy: 70)
        // Not narrower than the writing, however far someone pulls.
        right.coordinate(withNormalizedOffset: middle)
            .press(forDuration: 0.1, thenDragTo: pages.coordinate(withNormalizedOffset: CGVector(dx: 0.995, dy: 0.45)))
        shot("space-5-narrow", settle: 2)
        XCTAssertTrue(right.exists)

        tap(app.buttons["document.page"].firstMatch)
        tap(app.buttons["page.space.left"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any)["space.left"].firstMatch.waitForExistence(timeout: 10))
        tap(app.buttons["document.page"].firstMatch)
        tap(app.buttons["page.space.below"].firstMatch)
        shot("space-6-everywhere", settle: 2)
        let below = app.descendants(matching: .any)["space.below.0"].firstMatch
        guard below.waitForExistence(timeout: 10) else {
            XCTFail("The space below page one did not appear")
            return
        }
        if below.frame.midY > app.frame.height * 0.8 { pages.swipeUp(velocity: .slow) }
        let low = below.frame.midY
        below.coordinate(withNormalizedOffset: middle)
            .press(forDuration: 0.1, thenDragTo: below.coordinate(withNormalizedOffset: middle).withOffset(CGVector(dx: 0, dy: -70)))
        shot("space-7-shorter", settle: 2)
        XCTAssertLessThan(below.frame.midY, low - 30)
    }

    /// Pages of someone's own between the slides, and gone again.
    func testNewPageInAPDF() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        let pages = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        tap(app.segmentedControls["subjects.mode"].firstMatch.buttons.element(boundBy: 1))
        tap(app.buttons["document.page"].firstMatch)
        tap(app.buttons["notebook.newPage"].firstMatch)
        let own = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES '.*Page [0-9]+a of [0-9]+.*'")).firstMatch
        XCTAssertTrue(own.waitForExistence(timeout: 10))
        shot("ownpage-1-new", settle: 2)
        write(on: pages, from: 0.25, to: 0.7)
        shot("ownpage-2-written", settle: 2)
        // A finger takes a line over to the slide before, and Undo back.
        tap(app.buttons["pens.more"].firstMatch)
        tap(app.descendants(matching: .any)["pens.finger"].firstMatch)
        pages.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.6)).tap()
        pages.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.207))
            .press(forDuration: 0.6, thenDragTo: pages.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)), withVelocity: .slow, thenHoldForDuration: 1.5)
        XCTAssertTrue(app.descendants(matching: .any)["subjects.picked.frame"].firstMatch.waitForExistence(timeout: 5))
        shot("ownpage-2b-other-page", settle: 1)
        tap(app.buttons["pens.undo"].firstMatch)
        shot("ownpage-2c-undone", settle: 1)
        // The menu is for the page in sight, and the finger went to the slide.
        app.scrollViews["subjects.document"].firstMatch.swipeUp()
        tap(app.buttons["document.page"].firstMatch)
        shot("ownpage-3-menu")
        tap(app.buttons["notebook.paper"].firstMatch)
        XCTAssertTrue(app.buttons["paper.done"].firstMatch.waitForExistence(timeout: 10))
        shot("ownpage-4-paper", settle: 2)
        tap(app.buttons["paper.done"].firstMatch)

        openPageMenu("subjects.pages")
        XCTAssertTrue(app.buttons["pages.page.1"].firstMatch.waitForExistence(timeout: 10))
        shot("ownpage-5-grid", settle: 3)
        tapLast("Close")

        tap(app.buttons["document.page"].firstMatch)
        tap(app.buttons["page.delete"].firstMatch)
        // The message stays for six seconds, and each look here takes two.
        tap(app.buttons["toast.undo"].firstMatch)
        XCTAssertTrue(own.waitForExistence(timeout: 10))
        shot("ownpage-7-back", settle: 2)
        // The tours after this one want to see the slides.
        tap(app.buttons["document.page"].firstMatch)
        tap(app.buttons["page.delete"].firstMatch)
        XCTAssertTrue(own.waitForNonExistence(timeout: 10))
        // A page of the PDF can only be hidden. In the overview it is pale, and
        // a tap brings it back.
        tap(app.buttons["document.page"].firstMatch)
        shot("ownpage-8-hide", settle: 1)
        tap(app.buttons["page.hide"].firstMatch)
        shot("ownpage-9-hidden", settle: 2)
        openPageMenu("subjects.pages")
        let pale = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Hidden'")).firstMatch
        XCTAssertTrue(pale.waitForExistence(timeout: 10))
        shot("ownpage-10-pale", settle: 2)
        pale.tap()
        XCTAssertTrue(pale.waitForNonExistence(timeout: 5))
        shot("ownpage-11-back", settle: 1)
        tapLast("Close")
    }

    func testSecondFile() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        let pages = app.scrollViews.matching(identifier: "subjects.document")
        XCTAssertTrue(pages.firstMatch.waitForExistence(timeout: 15))
        openPageMenu("subjects.second")
        let files = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'second.file.'"))
        XCTAssertTrue(files.firstMatch.waitForExistence(timeout: 10))
        shot("second-1-choose")
        tap(files.firstMatch)
        XCTAssertTrue(app.buttons["second.close"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(pages.count, 2)
        // There is one bar of pens for both.
        XCTAssertEqual(app.otherElements.matching(identifier: "pens.bar").count, 1)
        shot("second-2-both", settle: 2)
        write(on: pages.element(boundBy: 1), from: 0.3, to: 0.7)
        write(on: pages.element(boundBy: 0), from: 0.3, to: 0.7)
        shot("second-3-written", settle: 2)
        tap(app.buttons["pens.undo"].firstMatch)
        shot("second-4-undo")
        tap(app.buttons["notebook.add"].firstMatch)
        shot("second-5-add")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.9)).tap()
        loop(from: CGVector(dx: 0.2, dy: 0.35), to: CGVector(dx: 0.8, dy: 0.5), picture: "second-6-loop", side: 1)
        XCTAssertTrue(app.descendants(matching: .any)["ask.panel"].firstMatch.waitForExistence(timeout: 10))
        shot("second-7-menu")
        tap(app.buttons["ask.close"].firstMatch)
        let handle = app.otherElements["second.handle"].firstMatch
        if handle.waitForExistence(timeout: 5) {
            handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.5)))
            shot("second-8-moved", settle: 2)
        } else {
            XCTFail("Nothing to move between the two files")
        }
        // It lies at any side: chosen in its menu, or carried there by its bar.
        let panel = app.descendants(matching: .any)["second.panel"].firstMatch, screen = app.frame
        let place = app.buttons["second.place"].firstMatch
        for (number, side) in ["Left", "Top", "Bottom"].enumerated() {
            tap(place)
            if number == 0 { shot("second-8b-places", settle: 1) }
            tap(app.buttons[side].firstMatch)
            shot("second-8\(["c", "d", "e"][number])-\(side.lowercased())", settle: 2)
        }
        XCTAssertEqual(panel.frame.maxY, screen.maxY, accuracy: 2)
        XCTAssertEqual(panel.frame.width, screen.width, accuracy: 2)
        // The file that lies there stays open all the time.
        XCTAssertEqual(pages.count, 2)
        let bar = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0)).withOffset(CGVector(dx: 0, dy: 24))
        bar.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.45)), withVelocity: .default, thenHoldForDuration: 0.4)
        shot("second-8f-carried", settle: 2)
        XCTAssertEqual(panel.frame.maxX, screen.maxX, accuracy: 2)
        XCTAssertGreaterThan(panel.frame.height, screen.height * 0.8)
        XCUIDevice.shared.orientation = .portrait
        shot("second-9-upright", settle: 3)
        tap(app.buttons["second.close"].firstMatch)
        XCTAssertTrue(app.buttons["second.close"].firstMatch.waitForNonExistence(timeout: 5))
        shot("second-10-closed", settle: 2)
    }

    func testLectureFullscreenAndRightTranscript() {
        launch(.landscapeLeft, .light, extra: [
            "-video.dock", "bottom", "-video.showsList", "<true/>",
            "-video.showsCaptions", "<false/>", "-video.transcriptOnRight", "<true/>",
        ])
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        tap(app.buttons["subjects.video"].firstMatch)

        let panel = app.descendants(matching: .any)["video.panel"].firstMatch
        let search = app.textFields["video.search"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 15))
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        XCTAssertGreaterThan(search.frame.midX, panel.frame.midX, "Transcript should be on the right")

        let line = app.buttons.containing(NSPredicate(format: "label CONTAINS 'log trick'")).firstMatch
        tap(line)
        tap(app.buttons["video.captions"].firstMatch)
        let subtitle = app.staticTexts["video.subtitle"].firstMatch
        wait("The selected subtitle is visible") { subtitle.exists && subtitle.label.contains("log trick") }
        shot("lecture-transcript-and-captions", settle: 0)

        tap(app.buttons["video.fullScreen"].firstMatch)
        let exitVideo = app.buttons["video.exitFullScreen"].firstMatch
        XCTAssertTrue(exitVideo.waitForExistence(timeout: 10))
        wait("The subtitle is still visible in fullscreen") { subtitle.exists && subtitle.label.contains("log trick") }
        shot("lecture-fullscreen-captions", settle: 0)
        tap(exitVideo)
        XCTAssertTrue(exitVideo.waitForNonExistence(timeout: 10))
        wait("The same subtitle is visible after exiting fullscreen") { subtitle.exists && subtitle.label.contains("log trick") }
        tap(app.buttons["video.close"].firstMatch)

        let menu = app.buttons["subjects.document.menu"].firstMatch
        tap(menu)
        tap(app.buttons["document.fullScreen"].firstMatch)
        let exitDocument = app.buttons["document.exitFullScreen"].firstMatch
        XCTAssertTrue(exitDocument.waitForExistence(timeout: 10))
        XCTAssertFalse(menu.exists && menu.isHittable)
        shot("document-fullscreen", settle: 0)
        tap(exitDocument)
        wait("The document menu is back") { menu.exists && menu.isHittable }
    }

    func testAskPanelBesideVideo() {
        launch(.landscapeLeft, .light, extra: [
            "-video.dock", "right", "-video.showsList", "<false/>",
            "-ask.size", "0.8",
        ])
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        tap(app.buttons["subjects.video"].firstMatch)

        let video = app.descendants(matching: .any)["video.panel"].firstMatch
        let ask = app.descendants(matching: .any)["ask.panel"].firstMatch
        let divider = app.descendants(matching: .any)["ask.handle"].firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 15))
        loop(from: CGVector(dx: 0.1, dy: 0.3), to: CGVector(dx: 0.7, dy: 0.52))
        XCTAssertTrue(ask.waitForExistence(timeout: 10))
        let language = app.descendants(matching: .any)["ask.language"].firstMatch
        XCTAssertTrue(language.exists && language.isHittable)

        let screen = app.frame
        let isDockedLeft = {
            divider.exists && ask.frame.minX < screen.minX + screen.width * 0.1 &&
                ask.frame.height > ask.frame.width && ask.frame.maxX <= video.frame.minX
        }
        tap(app.buttons["ask.more"].firstMatch)
        if ![app.buttons["Left"].firstMatch, app.menuItems["Left"].firstMatch].contains(where: { $0.exists && $0.isHittable }) {
            tap(menuItem("Place"))
        }
        tap(menuItem("Left"))
        wait("The AI panel docked left", until: isDockedLeft)

        tap(app.buttons["ask.more"].firstMatch)
        tap(menuItem("Smaller"))
        tap(app.buttons["ask.more"].firstMatch)
        let width = ask.frame.width
        tap(menuItem("Larger"))
        wait("The AI panel resized") { ask.frame.width > width + 15 }
        XCTAssertTrue(ask.frame.maxX <= video.frame.minX, "Resizing must stay beside the video")

        let beforeDivider = ask.frame.width
        let grip = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.05, thenDragTo: grip.withOffset(CGVector(dx: 65, dy: 0)))
        wait("The docked AI panel resized with the divider") { ask.frame.width > beforeDivider + 25 }
        XCTAssertTrue(ask.frame.maxX <= video.frame.minX)
        let dockedWidth = ask.frame.width
        let moveTo = CGVector(dx: 0.4, dy: 0.5)
        let moveTarget = CGPoint(x: app.frame.minX + app.frame.width * moveTo.dx, y: app.frame.minY + app.frame.height * moveTo.dy)
        ask.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.05))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: moveTo))
        wait("The AI panel moved with the drag") {
            ask.frame.width < dockedWidth - 20 &&
                abs(ask.frame.midX - moveTarget.x) < 30 &&
                abs(ask.frame.minY - (moveTarget.y - 24)) < 30
        }
        let resize = app.descendants(matching: .any)["ask.size"].firstMatch
        XCTAssertTrue(resize.waitForExistence(timeout: 5) && resize.isHittable)
        let widthBeforeResize = ask.frame.width, knob = resize.frame
        let point = CGPoint(
            x: knob.midX + (knob.midX < ask.frame.midX ? -60 : 60),
            y: knob.midY + (knob.midY < ask.frame.midY ? -60 : 60)
        )
        let destination = app.coordinate(withNormalizedOffset: CGVector(
            dx: (point.x - app.frame.minX) / app.frame.width,
            dy: (point.y - app.frame.minY) / app.frame.height
        ))
        resize.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: destination)
        wait("The floating AI panel resized") { ask.frame.width > widthBeforeResize + 20 }
        let beforePinch = ask.frame.size
        ask.pinch(withScale: 1.15, velocity: 1)
        wait("Two fingers resize the floating AI panel") {
            ask.frame.width > beforePinch.width + 5 || ask.frame.height > beforePinch.height + 5
        }
        ask.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.05))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5)))
        wait("The AI panel docked again") { isDockedLeft() && abs(ask.frame.width - dockedWidth) < 3 }
        XCTAssertTrue(ask.frame.maxX <= video.frame.minX)

        shot("ask-panel-beside-video", settle: 0)
        tap(app.buttons["ask.close"].firstMatch)
        XCTAssertTrue(ask.waitForNonExistence(timeout: 10))
        XCTAssertTrue(video.exists)
    }

    func testLectureVideo() {
        launch(.landscapeLeft, .light)
        open("Reinforcement Learning")
        // The folder says already that there is something to watch.
        let file = app.buttons["file.Policy Gradients"].firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 10))
        wait("The folder counts one video") { file.label.contains("1 video") }
        shot("video-1-folder")
        openFile("Policy Gradients")
        tap(app.buttons["subjects.video"].firstMatch)
        // A small window, and nothing else until someone asks for it.
        let window = app.descendants(matching: .any)["video.panel"].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["video.pageStart"].firstMatch.exists)
        shot("video-2-window", settle: 3)
        let first = window.frame
        let grip = window.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0)).withOffset(CGVector(dx: 0, dy: 20))
        // Not so far that it goes to the edge and stays there.
        grip.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.2)))
        shot("video-2b-moved", settle: 1)
        XCTAssertGreaterThan(window.frame.midX, first.midX + 200)
        let knob = app.descendants(matching: .any)["video.size"].firstMatch, small = window.frame.width
        knob.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: knob.coordinate(withNormalizedOffset: CGVector(dx: -3, dy: 3)))
        shot("video-2c-larger", settle: 1)
        XCTAssertGreaterThan(window.frame.width, small + 50)
        tap(app.buttons["video.list"].firstMatch)
        // It looks through the whole video first.
        _ = app.buttons["video.pageStart"].firstMatch.waitForExistence(timeout: 40)
        shot("video-2d-list", settle: 3)
        let line = app.buttons.containing(NSPredicate(format: "label CONTAINS 'log trick'")).firstMatch
        tap(line)
        let captions = app.buttons["video.captions"].firstMatch
        let subtitle = app.staticTexts["video.subtitle"].firstMatch
        tap(captions)
        XCTAssertTrue(subtitle.waitForExistence(timeout: 5))
        XCTAssertEqual(subtitle.label, "Here comes the log trick.")
        XCTAssertTrue(app.textFields["video.search"].firstMatch.exists)
        tap(app.buttons["video.list"].firstMatch)
        XCTAssertTrue(subtitle.exists)
        XCTAssertFalse(app.textFields["video.search"].firstMatch.exists)
        tap(captions)
        XCTAssertFalse(subtitle.exists)
        tap(app.buttons["video.list"].firstMatch)
        shot("video-3-jumped", settle: 3)
        tap(app.buttons["video.mark"].firstMatch)
        tap(app.buttons["Pages"].firstMatch)
        shot("video-4-pages", settle: 3)
        tap(app.buttons["Marked"].firstMatch)
        shot("video-5-marked")
        tap(app.buttons["video.menu"].firstMatch)
        shot("video-6-menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)).tap()
        tap(app.buttons["video.card"].firstMatch)
        shot("video-7-card", settle: 3)
        tap(app.buttons["Cancel"].firstMatch)
        XCUIDevice.shared.orientation = .portrait
        shot("video-8-upright", settle: 3)
        tap(app.buttons["video.close"].firstMatch)
        shot("video-9-closed", settle: 2)
    }

    /// Pushed over an edge the video stays there, and the slides make room. Its
    /// bar takes it away again.
    func testVideoAtTheEdges() {
        launch(.landscapeLeft, .light)
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        tap(app.buttons["subjects.video"].firstMatch)
        let window = app.descendants(matching: .any)["video.panel"].firstMatch, screen = app.frame
        XCTAssertTrue(window.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["video.mark"].firstMatch.waitForExistence(timeout: 15))
        let small = window.frame.width
        func bar(_ x: CGFloat) -> XCUICoordinate {
            window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0)).withOffset(CGVector(dx: 0, dy: 20))
        }
        func push(from x: CGFloat, to end: CGVector) {
            bar(x).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: end), withVelocity: .default, thenHoldForDuration: 0.4)
        }
        // From the left upper corner over the right edge.
        push(from: 0.25, to: CGVector(dx: 0.98, dy: 0.4))
        shot("dock-1-right", settle: 2)
        XCTAssertEqual(window.frame.maxX, screen.maxX, accuracy: 2)
        XCTAssertGreaterThan(window.frame.height, screen.height * 0.8)
        XCTAssertFalse(app.buttons["video.follows"].firstMatch.exists, "Its list waits until someone asks for it")
        tap(app.buttons["video.list"].firstMatch)
        shot("dock-2-list", settle: 3)
        XCTAssertTrue(app.descendants(matching: .any)["video.part"].firstMatch.exists)
        tap(app.buttons["video.list"].firstMatch)
        let line = app.descendants(matching: .any)["video.handle"].firstMatch, wide = window.frame.width
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.69, dy: 0.5)))
        shot("dock-3-narrower", settle: 2)
        XCTAssertLessThan(window.frame.width, wide - 40)
        // The same without dragging.
        for (number, edge) in ["Left", "Top", "Bottom"].enumerated() {
            tap(app.buttons["video.menu"].firstMatch)
            if number == 0 { shot("dock-4-menu", settle: 1) }
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Place'")).firstMatch)
            if number == 0 { shot("dock-5-places", settle: 1) }
            tap(app.buttons[edge].firstMatch)
            shot("dock-\(6 + number)-\(edge.lowercased())", settle: 2)
        }
        XCTAssertEqual(window.frame.maxY, screen.maxY, accuracy: 2)
        XCTAssertEqual(window.frame.width, screen.width, accuracy: 2)
        tap(app.buttons["video.list"].firstMatch)
        shot("dock-9-list-beside", settle: 3)
        tap(app.buttons["video.list"].firstMatch)
        // Away from its edge it is a small window again, under the finger.
        push(from: 0.5, to: CGVector(dx: 0.5, dy: 0.35))
        shot("dock-10-small", settle: 2)
        XCTAssertLessThan(window.frame.width, small + 60)
        tap(app.buttons["video.menu"].firstMatch)
        tap(app.buttons["Hide the Video"].firstMatch)
        let shown = app.buttons["video.shown"].firstMatch
        XCTAssertTrue(shown.waitForExistence(timeout: 5))
        shot("dock-11-hidden", settle: 1)
        tap(shown)
        XCTAssertTrue(shown.waitForNonExistence(timeout: 5))
        push(from: 0.5, to: CGVector(dx: 0.01, dy: 0.4))
        XCUIDevice.shared.orientation = .portrait
        shot("dock-12-upright", settle: 3)
        XCTAssertEqual(window.frame.minX, 0, accuracy: 2)
        tap(app.buttons["video.close"].firstMatch)
        shot("dock-13-closed", settle: 2)
    }

    /// Several videos of one lecture, from a file and from the internet.
    func testVideosOfALecture() {
        launch(.landscapeLeft, .light)
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        tap(app.buttons["subjects.video"].firstMatch)
        let title = app.buttons["video.title"].firstMatch, link = app.textFields["video.link"].firstMatch
        tap(title)
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        shot("videos-1-list", settle: 2)
        tap(link)
        link.typeText("youtube.com/playlist?list=PL1")
        tap(app.buttons["video.link.add"].firstMatch)
        XCTAssertTrue(app.staticTexts["video.link.wrong"].firstMatch.waitForExistence(timeout: 5))
        shot("videos-2-no-video")
        link.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40))
        link.typeText("https://youtu.be/2pWv7GOvuf0?t=100")
        tap(app.buttons["video.link.add"].firstMatch)
        let more = app.buttons.matching(identifier: "video.row.more")
        wait("Two videos in the list") { more.count == 2 }
        shot("videos-3-added", settle: 5)
        tap(more.element(boundBy: 1))
        tap(app.buttons["Rename…"].firstMatch)
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 90))
        name.typeText("First Lecture")
        tap(app.alerts.buttons["Rename"].firstMatch)
        XCTAssertTrue(app.buttons["video.row.First Lecture"].firstMatch.waitForExistence(timeout: 5))
        shot("videos-4-renamed", settle: 2)
        // Above the keyboard, and beside the list wherever the window is.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3)).tap()
        XCTAssertTrue(link.waitForNonExistence(timeout: 5))
        XCTAssertTrue(title.label.contains("First Lecture"))
        // On a Mac far away YouTube may ask who is watching. A picture tells.
        let page = app.descendants(matching: .any)["video.page"].firstMatch
        if page.waitForExistence(timeout: 5) { page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        shot("videos-5-link", settle: 8)
        // The list may still be open from the last time.
        if !app.buttons["video.startsNow"].firstMatch.exists { tap(app.buttons["video.list"].firstMatch) }
        tap(app.buttons["video.startsNow"].firstMatch)
        shot("videos-6-pages", settle: 1)
        tap(title)
        tap(app.buttons["video.row.Policy Gradients"].firstMatch)
        XCTAssertTrue(link.waitForNonExistence(timeout: 5))
        XCTAssertTrue(title.label.contains("Policy Gradients"))
        shot("videos-7-file", settle: 2)
        tap(title)
        tap(more.element(boundBy: 1))
        tap(app.buttons["Take Out of This Lecture"].firstMatch)
        XCTAssertTrue(app.buttons["video.putBack"].firstMatch.waitForExistence(timeout: 5))
        shot("videos-8-taken-out")
        tap(app.buttons["video.putBack"].firstMatch)
        XCTAssertTrue(app.buttons["video.row.First Lecture"].firstMatch.waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.6)).tap()
        tap(app.buttons["video.close"].firstMatch)
        tap(app.buttons["Close"].firstMatch)
        let file = app.buttons["file.Policy Gradients"].firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 10))
        wait("The folder counts both") { file.label.contains("2 videos") }
        tap(app.buttons["file.more.Policy Gradients"].firstMatch)
        tap(app.buttons["Watch the Lecture"].firstMatch)
        shot("videos-9-from-the-folder")
        tap(app.buttons["First Lecture"].firstMatch)
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertTrue(title.label.contains("First Lecture"))
        shot("videos-10-at-once", settle: 3)
    }

    /// An exam with questions from the cards.
    func testCardExam() {
        launch(.landscapeLeft, .light)
        open("Reinforcement Learning")
        giveCards()
        tap(app.buttons["Practice"].firstMatch)
        shot("cardexam-0-practice", settle: 2)
        tap(app.buttons["practice.new"].firstMatch)
        shot("cardexam-1-setup", settle: 3)
        tap(app.buttons["exam.start"].firstMatch)
        waitForWords(nil, "first question of an exam")
        shot("cardexam-2-question", settle: 1)
        let paper = app.scrollViews["subjects.paper"].firstMatch
        if paper.waitForExistence(timeout: 5) {
            let start = paper.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2))
            start.press(forDuration: 0.05, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3)))
        }
        tap(app.buttons["exam.mark"].firstMatch)
        tap(app.buttons["exam.next"].firstMatch)
        shot("cardexam-3-next", settle: 2)
        tap(app.buttons["exam.handIn"].firstMatch)
        shot("cardexam-4-handin", settle: 2)
        tap(app.buttons["exam.handIn.yes"].firstMatch)
        shot("cardexam-5-check", settle: 4)
        tap(app.buttons["exam.points.all"].firstMatch)
        shot("cardexam-6-points", settle: 2)
        tap(app.buttons["exam.done"].firstMatch)
        shot("cardexam-7-practice", settle: 3)
    }

    func testLecturesToCome() {
        launch(.landscapeLeft, .light)
        open("Reinforcement Learning")
        // Without an exam there is nothing to keep room for.
        setExam(daysFromNow: 4)
        shot("lectures-1-folder", settle: 3)
        tapBelow(app.buttons["lectures.set"].firstMatch)
        shot("lectures-2-form", settle: 3)
        tap(app.buttons["lectures.done"].firstMatch)
        shot("lectures-3-rows", settle: 3)
        tap(app.segmentedControls.buttons["Cards"].firstMatch)
        shot("lectures-4-way", settle: 3)
        // The other tours know the folder without one.
        tap(app.segmentedControls.buttons["Files"].firstMatch)
        tap(app.buttons["subjects.more"].firstMatch)
        tap(app.buttons["Exam Date…"].firstMatch)
        tapBelow(app.buttons["Remove Exam Date"].firstMatch)
    }

    func testQuickNote() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        tap(app.buttons["home.quick"].firstMatch)
        shot("quick-1-empty", settle: 3)
        tap(app.buttons["quick.paper.lines"].firstMatch)
        let paper = app.scrollViews["subjects.paper"].firstMatch
        if paper.waitForExistence(timeout: 5) {
            let start = paper.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2))
            start.press(forDuration: 0.05, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.3)))
        }
        shot("quick-2-written")
        tap(app.buttons["quick.folder"].firstMatch)
        shot("quick-3-folders")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap()
        tap(app.buttons["quick.done"].firstMatch)
        shot("quick-4-home", settle: 2)
        open("Not Sorted")
        shot("quick-5-not-sorted", settle: 3)
        tap(app.buttons["quick.move"].firstMatch)
        shot("quick-6-move")
    }

    func testQuickMap() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        tap(app.buttons["home.quick"].firstMatch)
        tap(app.buttons["quick.kind.map"].firstMatch)
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        shot("quick-7-map", settle: 3)
    }

    func testPlan() {
        launch(.landscapeLeft, .light)
        open("Plan")
        shot("plan-1-empty", settle: 3)
        tap(app.buttons["plan.add"].firstMatch)
        tap(app.buttons["plan.file"].firstMatch)
        shot("plan-2-files", settle: 2)
        tap(app.buttons["plan.file.Policy Gradients"].firstMatch)
        shot("plan-3-read", settle: 2)
        tap(app.buttons["plan.save"].firstMatch)
        tap(app.buttons["plan.add"].firstMatch)
        tap(app.segmentedControls.buttons["Other"].firstMatch)
        let words = app.textFields["plan.words"].firstMatch
        tap(words)
        words.typeText("Print the formulas")
        shot("plan-4-other")
        tap(app.buttons["plan.save"].firstMatch)
        shot("plan-5-week", settle: 2)
        tap(app.buttons["plan.done"].firstMatch)
        tap(app.buttons["plan.exams"].firstMatch)
        shot("plan-6-exams", settle: 2)
        tap(app.buttons["Next month"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'plan.free.'")).element(boundBy: 9))
        shot("plan-7-free-day")
        tap(app.buttons["Done"].firstMatch)
        tap(app.segmentedControls.buttons["Month"].firstMatch)
        shot("plan-8-month", settle: 2)
        open("Home")
        shot("plan-9-home", settle: 2)
        XCUIDevice.shared.orientation = .portrait
        open("Plan")
        shot("plan-10-portrait", settle: 2)
    }

    /// Makes a card from a slide, studies the cards of that page and sees the
    /// slide beside its card.
    func testCardsOfASlide() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        chooseDeck()
        openFile("Policy Gradients")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        tap(app.buttons["subjects.cards"].firstMatch)
        shot("cards-1-none", settle: 2)
        tap(app.buttons["slide.cards.add"].firstMatch)
        chooseTyping("subjects.card.kind")
        let question = app.descendants(matching: .any)["subjects.card.question"].firstMatch
        tap(question)
        question.typeText("What does the log trick do?")
        let answer = app.descendants(matching: .any)["subjects.card.answer"].firstMatch
        tap(answer)
        answer.typeText("It turns a gradient of a probability into an expectation")
        shot("cards-2-new", settle: 2)
        tap(app.buttons["subjects.card.add"].firstMatch)
        tap(app.buttons["subjects.cards"].firstMatch)
        shot("cards-3-one", settle: 3)
        tap(app.buttons["slide.cards.study"].firstMatch)

        let slide = app.descendants(matching: .any)["review.slide"].firstMatch
        XCTAssertTrue(slide.waitForExistence(timeout: 20))
        tap(slide)
        shot("cards-4-question", settle: 3)
        tap(app.buttons["Show Answer"].firstMatch)
        shot("cards-5-answer", settle: 3)
        tap(app.buttons["slide.open"].firstMatch)
        shot("cards-6-lecture", settle: 3)
        tap(app.buttons["Back to Card"].firstMatch)
        XCUIDevice.shared.orientation = .portrait
        shot("cards-7-portrait", settle: 3)
        // First the slide beside the card, then the cards.
        tapFront("Close")
        tapFront("Close")
        // The page whose cards were studied is there again.
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        shot("cards-7b-page-again", settle: 2)
        tapFront("Close")
        tap(app.buttons["subjects.more"].firstMatch)
        tap(app.buttons["subjects.slides"].firstMatch)
        shot("cards-8-all", settle: 4)
    }

    /// The reminder, what takes space, and the pages behind them.
    func testReminderAndSpace() {
        launch(.landscapeLeft, .light)
        openSetting("review")
        shot("space-1-reminder-off")
        let isOn = app.switches["reminder.on"].firstMatch
        tap(isOn.switches.firstMatch.exists ? isOn.switches.firstMatch : isOn)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        shot("space-2-reminder-on", settle: 3)
        XCTAssertTrue(app.descendants(matching: .any)["reminder.next"].firstMatch.waitForExistence(timeout: 5))
        openSetting("storage")
        shot("space-3-overview", settle: 4)
        tap(app.buttons["storage.videos"].firstMatch)
        shot("space-4-videos", settle: 2)
        tap(app.navigationBars.buttons["Files and Space"].firstMatch)
        tap(app.buttons["storage.oldVersions"].firstMatch)
        shot("space-5-old-versions", settle: 2)
    }

    /// Reads cards one after the other: good, later, fix, delete and undo.
    func testCheckCards() {
        launch(.landscapeLeft, .light)
        open("All Cards")
        tap(app.buttons["More"].firstMatch)
        tap(app.buttons["browse.check"].firstMatch)
        shot("check-1-first", settle: 4)
        tap(app.buttons["check.good"].firstMatch)
        tap(app.buttons["check.later"].firstMatch)
        shot("check-2-third", settle: 3)
        tap(app.buttons["check.fix"].firstMatch)
        waitForWords("apprendre", "editor over the check of cards")
        shot("check-3-fix", settle: 1)
        tapLast("Cancel")
        tap(app.buttons["check.delete"].firstMatch)
        shot("check-4-deleted", settle: 2)
        tap(app.buttons["toast.undo"].firstMatch)
        shot("check-5-undone", settle: 3)
        XCUIDevice.shared.orientation = .portrait
        shot("check-6-portrait", settle: 3)
        tap(app.buttons["check.close"].firstMatch)
    }

    /// A PDF that another app shares: it asks for the folder and opens. With a
    /// document open the next one lies on top of it.
    func testSharedPDF() throws {
        launch(.landscapeLeft, .light)
        app.open(try sharedPDF("Lecture 9 - Actor and Critic"))
        XCTAssertTrue(app.buttons["shared.in.Reinforcement Learning"].firstMatch.waitForExistence(timeout: 10), "Nobody asks for the folder")
        shot("shared-1-folder", settle: 2)
        tap(app.buttons["shared.newFolder"].firstMatch)
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText("From the Browser")
        tap(app.alerts.buttons["Create"].firstMatch)
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15), "The shared lecture does not open")
        shot("shared-2-open", settle: 2)
        app.open(try sharedPDF("Lecture 10 - Deep Networks"))
        tap(app.buttons["shared.in.From the Browser"].firstMatch)
        shot("shared-3-second", settle: 3)
        tapFront("Close")
        shot("shared-5-shelf", settle: 2)
        XCTAssertTrue(app.buttons["file.Lecture 10 - Deep Networks"].firstMatch.waitForExistence(timeout: 5))
    }

    /// Where another app would have it.
    private func sharedPDF(_ name: String) throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "\(name).pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 960, height: 540)).writePDF(to: url) { context in
            for page in 1...3 {
                context.beginPage()
                name.draw(at: CGPoint(x: 80, y: 80), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 44)])
                "Slide \(page)".draw(at: CGPoint(x: 80, y: 180), withAttributes: [.font: UIFont.systemFont(ofSize: 30)])
            }
        }
        return url
    }

    /// The day before an exam, the question after it, and a folder that is put
    /// away and comes back.
    func testExamDays() {
        launch(.landscapeLeft, .light)
        open("Statistics")
        tap(app.buttons["subjects.more"].firstMatch)
        tap(app.buttons["Choose Deck…"].firstMatch)
        tap(app.buttons["Robotics"].firstMatch)
        setExam(daysFromNow: 1)
        open("Home")
        shot("exam-days-1-tomorrow", settle: 4)
        if app.buttons["exam.lastLook"].firstMatch.waitForExistence(timeout: 5) {
            tap(app.buttons["exam.lastLook"].firstMatch)
            shot("exam-days-2-last-look", settle: 5)
            tapFront("Close")
        } else {
            XCTFail("No cards for a last look")
        }
        open("Statistics")
        setExam(daysFromNow: 0)
        open("Home")
        shot("exam-days-3-over", settle: 3)
        tap(app.buttons["exam.answer"].firstMatch)
        shot("exam-days-4-question", settle: 2)
        tap(app.buttons["afterExam.write"].firstMatch)
        shot("exam-days-5-asked", settle: 4)
        tapFront("Close")
        tap(app.buttons["exam.answer"].firstMatch)
        tap(app.buttons["afterExam.done"].firstMatch)
        shot("exam-days-6-put-away", settle: 3)
        open("Put Away")
        shot("exam-days-7-list", settle: 2)
        tap(app.buttons["putAway.back"].firstMatch)
        shot("exam-days-8-back", settle: 3)
        open("Statistics")
        tap(app.buttons["subjects.more"].firstMatch)
        tap(app.buttons["Exam Date…"].firstMatch)
        tapBelow(app.buttons["Remove Exam Date"].firstMatch)
        tap(app.buttons["subjects.more"].firstMatch)
        tap(app.buttons["Take Deck Out"].firstMatch)
        shot("exam-days-9-folder", settle: 2)
    }

    /// How a page was before: look at it, go back, and undo that.
    func testOlderWriting() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        let pages = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        tap(app.segmentedControls.buttons["Write"].firstMatch)
        write(on: pages, from: 0.3, to: 0.6)
        shot("older-1-written", settle: 3)
        lookBack()
        shot("older-2-before", settle: 3)
        tap(app.buttons["older.after"].firstMatch)
        shot("older-3-now", settle: 3)
        XCTAssertFalse(app.buttons["older.goBack"].firstMatch.isEnabled)
        tap(app.buttons["older.before"].firstMatch)
        tap(app.buttons["older.goBack"].firstMatch)
        shot("older-4-back", settle: 2)
        tap(app.buttons["toast.undo"].firstMatch)
        shot("older-5-undone", settle: 3)
        lookBack()
        shot("older-6-two-more", settle: 3)
        XCUIDevice.shared.orientation = .portrait
        shot("older-7-portrait", settle: 3)
        tap(app.buttons["older.close"].firstMatch)
        shot("older-8-closed", settle: 2)
    }

    /// What a box can hold, with a derivation that is longer than any box.
    func testMapBox() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        chooseDeck()
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Map…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Monte Carlo\n")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        newBox("Incremental Sample Mean")
        touch(box: "Incremental")
        tap(menuItem("Open"))
        tap(app.buttons["map.box.text"].firstMatch)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
        app.typeText("Update the previous mean without storing all past returns.")
        shot("box-1-sheet", settle: 1)
        tap(app.buttons["map.box.formula"].firstMatch)
        shot("box-2-formula", settle: 2)
        let tex = typesFormula()
        XCTAssertTrue(tex.waitForExistence(timeout: 10))
        tex.tap()
        tex.typeText("V_n = V_{n-1} + \\frac{1}{n}(G_n - V_{n-1})")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 3))
        tap(app.buttons["formula.save"].firstMatch)
        shot("box-3-filled", settle: 2)
        tap(app.buttons["map.box.derivation"].firstMatch)
        let paper = app.scrollViews["subjects.paper"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 10))
        write(on: paper, from: 0.1, to: 0.7)
        shot("box-4-derivation", settle: 2)
        tap(app.buttons["subjects.derivation.close"].firstMatch)
        shot("box-5-map", settle: 2)
        touch(box: "Incremental")
        tap(menuItem("More"))
        shot("box-6-more", settle: 1)
        tap(menuItem("Show Only Its Name"))
        shot("box-7-name", settle: 2)
        tap(app.buttons["subjects.document.menu"].firstMatch)
        tap(app.buttons["map.cards"].firstMatch)
        let make = app.buttons["map.cards.make"].firstMatch
        XCTAssertTrue(make.waitForExistence(timeout: 10))
        shot("box-8-cards", settle: 2)
        tap(make)
        shot("box-9-made", settle: 2)
    }

    /// What is new goes into the chosen box, its parts change their order, its
    /// letters get larger, and a fault can be kept with a picture.
    func testBoxParts() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>", "-map.pen.knows", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Map…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Value\n")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        newBox("Bias")
        for (number, words) in ["More data does not help", "A larger model helps"].enumerated() {
            // It stays chosen, and another tap would type its name.
            if number == 0 { touch(box: "Bias") }
            tap(app.buttons["notebook.add"].firstMatch)
            XCTAssertTrue(app.buttons["map.add.text"].firstMatch.waitForExistence(timeout: 5), "It has a place for the box")
            if number == 0 { shot("parts-1-add", settle: 1) }
            tap(app.buttons["map.add.text"].firstMatch)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.5))
            app.typeText(words)
            tap(app.buttons["map.box.done"].firstMatch)
        }
        let grips = app.descendants(matching: .any).matching(identifier: "map.part")
        XCTAssertTrue(grips.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(grips.count, 2)
        shot("parts-2-grips", settle: 2)
        let boxes = app.descendants(matching: .any).matching(identifier: "map.box"), before = boxes.count
        let grip = grips.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.78)))
        shot("parts-3-out", settle: 2)
        XCTAssertEqual(boxes.count, before + 1, "A part that is dragged out is a box of its own")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
        touch(box: "Bias")
        tap(menuItem("Look"))
        tap(menuItem("Text"))
        shot("parts-4-letters", settle: 1)
        tap(menuItem("Larger"))
        tap(menuItem("Larger"))
        shot("parts-5-larger", settle: 1)
        tap(menuItem("Right"))
        shot("parts-5b-right", settle: 1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
        tap(app.buttons["pens.type"].firstMatch)
        shot("parts-6-type", settle: 1)
        tap(app.buttons["subjects.document.menu"].firstMatch)
        shot("parts-7-menu", settle: 1)
        // The last lines of a long menu come with a swipe.
        if !app.buttons["document.problem"].firstMatch.waitForExistence(timeout: 2) { app.buttons["map.cards"].firstMatch.swipeUp() }
        tap(app.buttons["document.problem"].firstMatch)
        let words = app.descendants(matching: .any)["problem.words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 8))
        app.typeText("The box jumped")
        shot("parts-8-problem", settle: 2)
        tap(app.buttons["problem.save"].firstMatch)
        XCTAssertTrue(words.waitForNonExistence(timeout: 15), "It is not saved")
        shot("parts-9-saved", settle: 0.5)
    }

    /// Boxes with nothing but the pen: four lines are a box, letters are
    /// written in it, and a line out of it makes the next one.
    func testMapPen() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Map…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Bellman\n")
        let paper = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 15))
        // The pens are there at once.
        XCTAssertTrue(app.buttons["pens.more"].firstMatch.waitForExistence(timeout: 5))
        shot("pen-1-hint", settle: 2)
        if app.buttons["Got It"].firstMatch.exists { app.buttons["Got It"].firstMatch.tap() }
        func line(_ from: (Double, Double), _ to: (Double, Double)) {
            let start = paper.coordinate(withNormalizedOffset: CGVector(dx: from.0, dy: from.1))
            start.press(forDuration: 0, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: to.0, dy: to.1)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        let boxes = app.descendants(matching: .any).matching(identifier: "map.box")
        let before = boxes.count
        line((0.62, 0.2), (0.93, 0.2))
        line((0.93, 0.2), (0.93, 0.48))
        line((0.93, 0.48), (0.62, 0.48))
        line((0.62, 0.48), (0.62, 0.2))
        shot("pen-2-box", settle: 1)
        XCTAssertGreaterThan(boxes.count, before)
        // "HILL" in the upper part of the box.
        for (from, to) in [
            ((0.64, 0.22), (0.64, 0.27)), ((0.66, 0.22), (0.66, 0.27)), ((0.64, 0.245), (0.66, 0.245)), ((0.68, 0.22), (0.68, 0.27)),
            ((0.70, 0.22), (0.70, 0.27)), ((0.70, 0.27), (0.72, 0.27)), ((0.74, 0.22), (0.74, 0.27)), ((0.74, 0.27), (0.76, 0.27)),
        ] { line(from, to) }
        shot("pen-3-writing", settle: 0.5)
        shot("pen-4-type", settle: 9)
        line((0.78, 0.48), (0.78, 0.68))
        shot("pen-5-branch", settle: 2)
        tap(app.buttons["pens.more"].firstMatch)
        shot("pen-6-menu", settle: 1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
        // A finger on a box chooses it, and brings its menu. The pens stay.
        // It is as high as what is in it by now.
        let first = boxes.allElementsBoundByIndex.first { $0.frame.midX > app.frame.midX && $0.frame.midY < app.frame.midY }
        first?.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(menuItem("Open").exists)
        XCTAssertTrue(app.buttons["pens.more"].firstMatch.exists)
        shot("pen-7-chosen", settle: 2)
        // The next line of the pen lets go of the box.
        line((0.1, 0.7), (0.2, 0.72))
        XCTAssertTrue(app.buttons["pens.more"].firstMatch.waitForExistence(timeout: 5))
        shot("pen-8-pens", settle: 1)
        tap(app.buttons["subjects.document.menu"].firstMatch)
        XCTAssertTrue(app.buttons["map.tidy"].firstMatch.waitForExistence(timeout: 5))
        noKeyboard("over the menu after a box was chosen")
        tap(app.buttons["map.tidy"].firstMatch)
        shot("pen-9-tidy", settle: 2)
    }

    /// Everything else that the pen does on a map: writing beside all boxes, a
    /// loop that chooses, and a scribble that deletes.
    func testMapWishes() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>", "-map.pen.knows", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Map…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Policies\n")
        let paper = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["pens.more"].firstMatch.waitForExistence(timeout: 5))
        let boxes = app.descendants(matching: .any).matching(identifier: "map.box")
        func wait(for count: Int, _ what: String) {
            let end = Date.now.addingTimeInterval(20)
            while boxes.count != count, .now < end { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3)) }
            XCTAssertEqual(boxes.count, count, what)
        }
        let before = boxes.count
        draw([(0.65, 0.15), (0.9, 0.15), (0.9, 0.33), (0.65, 0.33), (0.65, 0.15)], on: paper)
        wait(for: before + 1, "A box in one line")
        // "HILL" where nothing is.
        let letters: [[(Double, Double)]] = [
            [(0.68, 0.62), (0.68, 0.68)], [(0.70, 0.62), (0.70, 0.68)], [(0.68, 0.65), (0.70, 0.65)], [(0.72, 0.62), (0.72, 0.68)],
            [(0.74, 0.62), (0.74, 0.68), (0.76, 0.68)], [(0.78, 0.62), (0.78, 0.68), (0.80, 0.68)],
        ]
        for letter in letters { draw(letter, on: paper, seconds: 0.2) }
        shot("wish-1-anywhere", settle: 0.2)
        wait(for: before + 2, "Writing gets a box")
        shot("wish-2-its-box", settle: 1)
        draw([(0.6, 0.1), (0.95, 0.1), (0.95, 0.75), (0.6, 0.75), (0.6, 0.1)], on: paper, seconds: 1.5)
        shot("wish-3-chosen", settle: 1)
        XCTAssertTrue(app.buttons["map.done"].firstMatch.exists, "A loop chooses")
        XCTAssertEqual(boxes.count, before + 2)
        // Below the bar of the chosen boxes: a line that begins on it belongs to it.
        draw(zigzag(from: 0.63, to: 0.93, top: 0.17, bottom: 0.36), on: paper, seconds: 1.5)
        wait(for: before + 1, "A scribble deletes a box")
        shot("wish-4-deleted", settle: 1)
        tap(app.buttons["pens.undo"].firstMatch)
        wait(for: before + 2, "Undo brings it back")
        shot("wish-5-undone", settle: 1)
        // From the first box down to the other one, and then the same word on
        // that line.
        draw([(0.74, 0.33), (0.74, 0.6)], on: paper)
        shot("wish-6-line", settle: 1)
        for letter in letters { draw(letter.map { ($0.0 + 0.02, $0.1 - 0.18) }, on: paper, seconds: 0.2) }
        let words = app.buttons["map.line"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 25), "Words on a line belong to it")
        XCTAssertEqual(boxes.count, before + 2, "They are no box")
        shot("wish-7-its-words", settle: 1)
        // Touches go through it to the map.
        words.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["map.line.words"].firstMatch.waitForExistence(timeout: 8), "A tap on them changes them")
        shot("wish-8-other-words", settle: 1)
    }

    private func zigzag(from left: Double, to right: Double, top: Double, bottom: Double) -> [(Double, Double)] {
        (0...12).map { step in
            let part = Double(step) / 12
            return (left + (right - left) * part, step.isMultiple(of: 2) ? top : bottom)
        }
    }

    /// A clean circle, and a word that is scribbled out, on usual paper.
    func testPenWishes() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Notebook…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Shapes\n")
        let paper = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 15))
        shot("shape-1-empty", settle: 1)
        func circle(_ x: Double, _ y: Double) -> [(Double, Double)] {
            (0...24).map { step in
                let angle = Double(step) / 24 * 2 * Double.pi - 1.5
                let wide = 0.07 + 0.006 * sin(angle * 3)
                return (x + cos(angle) * wide, y + sin(angle) * wide * 1.35)
            }
        }
        draw(circle(0.3, 0.3), on: paper)
        draw(circle(0.55, 0.3), on: paper, hold: 1.2)
        shot("shape-2-rough-and-clean", settle: 1)
        for x in [0.3, 0.34, 0.38] { draw([(x, 0.6), (x, 0.68)], on: paper, seconds: 0.2) }
        shot("shape-3-word", settle: 0.5)
        draw(zigzag(from: 0.28, to: 0.405, top: 0.58, bottom: 0.7), on: paper, seconds: 1.2)
        shot("shape-4-deleted", settle: 1.5)
        tap(app.buttons["pens.undo"].firstMatch)
        shot("shape-5-undone", settle: 1)
    }

    /// Nobody types here: the map begins at once, and the pen writes in the
    /// middle what it is about.
    func testMapWithoutAName() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Map…"].firstMatch)
        shot("begin-1-sheet", settle: 2)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        tap(app.buttons["notebook.save"].firstMatch)
        let paper = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 15))
        shot("begin-2-empty", settle: 2)
        func line(_ from: (Double, Double), _ to: (Double, Double)) {
            let start = paper.coordinate(withNormalizedOffset: CGVector(dx: from.0, dy: from.1))
            start.press(forDuration: 0, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: to.0, dy: to.1)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        // "HI"
        line((0.47, 0.49), (0.47, 0.54))
        line((0.49, 0.49), (0.49, 0.54))
        line((0.47, 0.515), (0.49, 0.515))
        line((0.51, 0.49), (0.51, 0.54))
        shot("begin-3-written")
        shot("begin-4-type", settle: 10)
        tapFront("Close")
        XCTAssertTrue(app.buttons["subjects.add"].firstMatch.waitForExistence(timeout: 10))
        shot("begin-5-folder", settle: 2)
    }

    /// Many boxes and lines, one right after the other, and the app still
    /// answers at once.
    func testMapStress() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Map…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Full\n")
        let paper = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 15))
        func line(_ from: (Double, Double), _ to: (Double, Double)) {
            let start = paper.coordinate(withNormalizedOffset: CGVector(dx: from.0, dy: from.1))
            start.press(forDuration: 0, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: to.0, dy: to.1)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        for row in 0..<3 {
            for column in 0..<2 {
                let x = column == 0 ? 0.05 : 0.68, y = 0.12 + Double(row) * 0.24
                line((x, y), (x + 0.24, y))
                line((x + 0.24, y), (x + 0.24, y + 0.16))
                line((x + 0.24, y + 0.16), (x, y + 0.16))
                line((x, y + 0.16), (x, y))
                for letter in 0..<4 {
                    let place = x + 0.03 + Double(letter) * 0.03
                    line((place, y + 0.04), (place, y + 0.09))
                    line((place, y + 0.09), (place + 0.015, y + 0.09))
                }
                paper.coordinate(withNormalizedOffset: CGVector(dx: x + 0.2, dy: y + 0.13)).tap()
                paper.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
            }
        }
        shot("stress-1-full", settle: 1)
        let start = Date.now
        tap(app.buttons["subjects.document.menu"].firstMatch)
        XCTAssertTrue(app.buttons["map.tidy"].firstMatch.waitForExistence(timeout: 5))
        // The simulator is slow, but never as slow as an app that is stuck.
        XCTAssertLessThan(Date.now.timeIntervalSince(start), 9)
        noKeyboard("over the menu of a full map")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
        shot("stress-2-type", settle: 12)
        paper.pinch(withScale: 0.6, velocity: -1)
        shot("stress-3-small", settle: 1)
        paper.pinch(withScale: 2, velocity: 1)
        shot("stress-4-large", settle: 1)
        tapFront("Close")
        XCTAssertTrue(app.buttons["subjects.add"].firstMatch.waitForExistence(timeout: 10))
    }

    /// The name of a box is underlined in the slides, and leads to the box.
    func testWordLinks() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<false/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Map…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Ideas\n")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        // With a pencil a new box is empty paper. Its name can be typed too.
        tap(app.buttons["notebook.add"].firstMatch)
        tap(app.buttons["map.new"].firstMatch)
        app.descendants(matching: .any).matching(identifier: "map.box").matching(NSPredicate(format: "NOT label CONTAINS 'Ideas'")).firstMatch.tap()
        tap(menuItem("Open"))
        let title = app.textFields["map.box.name"].firstMatch
        tap(title)
        title.typeText("Critic")
        tap(app.buttons["map.box.text"].firstMatch)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
        app.typeText("Says how good an action was, so the actor learns with less noise.")
        tapLast("Done")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
        tapFront("Close")
        openFile("Policy Gradients")
        let pages = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        pages.swipeUp()
        pages.swipeUp()
        shot("words-1-slide", settle: 3)
        let word = app.descendants(matching: .any).matching(identifier: "word.link").firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 10))
        word.tap()
        shot("words-2-meaning", settle: 2)
        tap(app.buttons["word.map"].firstMatch)
        shot("words-3-map", settle: 3)
    }

    /// A card that is written with the pen on both sides.
    func testCardWithThePen() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>", "-cards.kind", "written"])
        open("Reinforcement Learning")
        chooseDeck()
        openFile("Policy Gradients")
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        tap(app.buttons["subjects.cards"].firstMatch)
        tap(app.buttons["slide.cards.add"].firstMatch)
        let papers = app.scrollViews.matching(identifier: "subjects.paper")
        XCTAssertTrue(papers.firstMatch.waitForExistence(timeout: 10))
        shot("pencard-1-empty", settle: 2)
        // The sheet and what can be scrolled in it stay where they are, also
        // when the pen goes up and down.
        let place = papers.firstMatch.frame
        up(on: papers.firstMatch, at: 0.2)
        up(on: papers.firstMatch, at: 0.28)
        write(on: papers.firstMatch, from: 0.32, to: 0.6)
        XCTAssertEqual(papers.firstMatch.frame, place)
        shot("pencard-2-reading", settle: 0.2)
        shot("pencard-3-read", settle: 8)
        XCTAssertEqual(papers.firstMatch.frame, place, "The type moves the paper")
        // The answer has room below the question, without scrolling.
        XCTAssertEqual(papers.count, 2)
        write(on: papers.element(boundBy: papers.count - 1), from: 0.1, to: 0.6)
        tap(app.buttons["subjects.card.next"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any)["subjects.card.added"].firstMatch.waitForExistence(timeout: 20))
        shot("pencard-5-next", settle: 2)
    }

    /// A piece of a slide in my own words, as a card and on a map.
    func testSummary() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        let pages = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        // A line over the printed words: the loop takes both.
        write(on: pages, from: 0.35, to: 0.6)
        lasso(from: CGVector(dx: 0.05, dy: 0.12), to: CGVector(dx: 0.8, dy: 0.5))
        shot("summary-0-both", settle: 1)
        tap(menuItem("More"))
        shot("summary-0b-more", settle: 1)
        tap(menuItem("My Summary…"))
        XCTAssertTrue(app.descendants(matching: .any)["summary.kind"].firstMatch.waitForExistence(timeout: 10))
        shot("summary-1-pen", settle: 2)
        let words = app.descendants(matching: .any)["summary.text"].firstMatch
        chooseTyping("summary.side")
        tap(words)
        words.typeText("Good ways get more weight\nNo model is needed\nThe steps are noisy")
        shot("summary-2-typed", settle: 2)
        tap(app.buttons["summary.card"].firstMatch)
        XCTAssertTrue(app.buttons["subjects.card.add"].firstMatch.waitForExistence(timeout: 15))
        shot("summary-3-card", settle: 2)
    }

    /// Questions about a piece of a slide. `test_computer.py` answers them.
    func testAskAboutAPiece() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>", "-cards.kind", "typed"])
        open("Reinforcement Learning")
        chooseDeck()
        openFile("Policy Gradients")
        let pages = app.scrollViews["subjects.document"].firstMatch, panel = app.descendants(matching: .any)["ask.panel"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        loop(from: CGVector(dx: 0.05, dy: 0.3), to: CGVector(dx: 0.4, dy: 0.5))
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        shot("ask-0-panel", settle: 1)
        // Whoever goes on writing does not have to close it.
        write(on: pages, from: 0.1, to: 0.3)
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        loop(from: CGVector(dx: 0.05, dy: 0.3), to: CGVector(dx: 0.4, dy: 0.5))
        XCTAssertTrue(app.buttons["ask.explain"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["ask.context"].firstMatch.exists)
        shot("ask-1-menu", settle: 1)
        tap(app.buttons["ask.explain"].firstMatch)
        shot("ask-2-who", settle: 2)
        XCTAssertTrue(app.buttons["chat.chatGPT"].firstMatch.exists)
        tap(app.descendants(matching: .any)["assistant.openRouter"].firstMatch)
        shot("ask-2b-service", settle: 1)
        goBack(to: "Who Should Answer?")
        tap(app.descendants(matching: .any)["assistant.computer"].firstMatch)
        shot("ask-3-computer", settle: 2)
        let link = app.textFields["computer.link"].firstMatch
        tap(link)
        link.typeText("amgi://computer?host=127.0.0.1&port=8377&key=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8\n")
        shot("ask-4-connected", settle: 3)
        tap(app.buttons["assistant.goOn"].firstMatch)
        XCTAssertTrue(app.webViews.buttons["New Card…"].firstMatch.waitForExistence(timeout: 20))
        shot("ask-5-answer", settle: 3)
        // The answer stays while someone writes on the slide.
        write(on: pages, from: 0.1, to: 0.3)
        XCTAssertTrue(panel.exists)
        tap(app.buttons["ask.prompts.more"].firstMatch)
        tap(app.buttons["ask.prompt.example"].firstMatch)
        shot("ask-6-example", settle: 5)
        tap(app.buttons["ask.next"].firstMatch)
        shot("ask-6b-next", settle: 1)
        XCTAssertTrue(app.webViews.buttons["New Card…"].firstMatch.exists)
        XCTAssertTrue(app.webViews.buttons["Add to page"].firstMatch.exists)
        // An empty question starts with the pen on an iPad.
        if !app.descendants(matching: .any)["ask.words"].firstMatch.exists { tap(app.buttons["ask.side"].firstMatch) }
        let words = app.descendants(matching: .any)["ask.words"].firstMatch
        tap(words)
        words.typeText("What is the baseline for?")
        XCTAssertTrue(app.webViews.buttons["New Card…"].firstMatch.exists)
        XCTAssertTrue(app.webViews.buttons["Add to page"].firstMatch.exists)
        shot("ask-7-question", settle: 1)
        tap(app.buttons["ask.send"].firstMatch)
        XCTAssertTrue(app.webViews.buttons["New Card…"].firstMatch.waitForExistence(timeout: 20))
        let replyPicker = app.buttons["ask.reply"].firstMatch
        tap(replyPicker)
        let firstReply = app.buttons["Reply 1: Explain"].firstMatch
        XCTAssertTrue(firstReply.waitForExistence(timeout: 5))
        tap(firstReply)
        XCTAssertTrue(replyPicker.label.contains("Reply 1: Explain"))
        // The window goes anywhere.
        let before = panel.frame
        panel.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: before.width * 0.5, dy: 14))
            .press(forDuration: 0.1, thenDragTo: pages.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.3)))
        XCTAssertNotEqual(panel.frame.minX, before.minX)
        shot("ask-7b-moved", settle: 1)
        tap(app.webViews.buttons["New Card…"].firstMatch)
        XCTAssertTrue(app.buttons["subjects.card.add"].firstMatch.waitForExistence(timeout: 15))
        shot("ask-8-card", settle: 2)
        // The formula looks like one. Its code comes with a tap.
        tap(app.buttons["subjects.card.answer.change"].firstMatch)
        shot("ask-8b-words", settle: 1)
    }

    /// The code of a helper opens the app. Nothing happens before a yes.
    func testLinkOfAComputer() {
        launch(.landscapeLeft, .light)
        app.open(URL(string: "amgi://computer?host=127.0.0.1&port=8377&key=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8")!)
        XCTAssertTrue(app.buttons["computer.connect"].firstMatch.waitForExistence(timeout: 15))
        shot("ask-9-link", settle: 1)
        tap(app.buttons["computer.connect"].firstMatch)
        shot("ask-10-linked", settle: 3)
        tap(app.buttons["Done"].firstMatch)
        openSetting("handwriting")
        shot("ask-11-readers", settle: 2)
        openSetting("assistant")
        shot("ask-12-helpers", settle: 2)
    }

    /// The short pictures in the settings, each at its best moment and moving.
    func testHowThingsWork() {
        launch(.landscapeLeft, .light)
        openSetting("howTo")
        shot("howto-1-all", settle: 3)
        for topic in ["add", "ask", "loop", "hands", "beside", "watch", "cover", "map", "type", "times", "exam", "search"] {
            let tile = app.buttons["howto.\(topic)"].firstMatch
            if !tile.isHittable { app.swipeUp() }
            tap(tile)
            shot("howto-2-\(topic)", settle: 4)
            tap(app.navigationBars.buttons["How Things Work"].firstMatch)
        }
    }

    /// One search for slides, cards, own writing and what was said.
    func testSearch() {
        launch(.landscapeLeft, .light)
        open("Search")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        shot("search-1-start", settle: 1)
        field.tap()
        field.typeText("gradient")
        XCTAssertTrue(app.buttons["search.part.everything"].firstMatch.waitForExistence(timeout: 30))
        shot("search-2-everything", settle: 6)
        app.swipeUp()
        shot("search-3-more", settle: 2)
        app.swipeDown()
        let slides = app.buttons["search.part.slides"].firstMatch
        XCTAssertTrue(slides.waitForExistence(timeout: 10))
        tap(slides)
        shot("search-4-slides", settle: 3)
        tap(app.buttons["search.place"].firstMatch)
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["found.next"].firstMatch.waitForExistence(timeout: 10))
        shot("search-5-slide", settle: 2)
        tap(app.buttons["found.close"].firstMatch)
        tapFront("Close")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "gradeint")
        XCTAssertTrue(app.buttons["search.suggestion"].firstMatch.waitForExistence(timeout: 15))
        shot("search-6-did-you-mean", settle: 1)
        tap(app.buttons["search.suggestion"].firstMatch)
        XCTAssertTrue(app.buttons["search.part.slides"].firstMatch.waitForExistence(timeout: 15))
        field.tap()
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "neural")
        let deck = app.descendants(matching: .any)["search.shelf"].firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 15))
        shot("search-7-deck", settle: 2)
        tap(deck)
        XCTAssertTrue(app.descendants(matching: .any)["deck.study"].firstMatch.waitForExistence(timeout: 15))
        shot("search-8-deck-page", settle: 2)
    }

    /// Handwriting in the hand: one line, a box around two, and the lasso.
    func testHands() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Notebook…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Hands\n")
        let paper = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["pens.0"].firstMatch.waitForExistence(timeout: 10))
        func place(_ x: Double, _ y: Double) -> XCUICoordinate { paper.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        for y in [0.2, 0.45] { place(0.3, y).press(forDuration: 0.05, thenDragTo: place(0.45, y + 0.02)) }
        // From here on the finger holds things, and the pencil would write.
        tap(app.buttons["pens.more"].firstMatch)
        tap(app.descendants(matching: .any)["pens.finger"].firstMatch)
        place(0.05, 0.6).tap()
        shot("hands-1-written", settle: 2)
        for label in ["Select All", "Insert Space"] {
            XCTAssertFalse(app.menuItems[label].exists || app.buttons[label].exists, "A tap on empty paper opens no menu: \(label)")
        }
        let frame = app.descendants(matching: .any)["subjects.picked.frame"].firstMatch
        place(0.36, 0.21).press(forDuration: 0.6)
        XCTAssertTrue(frame.waitForExistence(timeout: 5), "a held line gets a frame")
        shot("hands-2-held", settle: 1)
        place(0.05, 0.75).tap()
        place(0.05, 0.75).tap()
        XCTAssertTrue(frame.waitForNonExistence(timeout: 5))
        place(0.36, 0.21).press(forDuration: 0.6, thenDragTo: place(0.6, 0.3))
        XCTAssertTrue(frame.waitForExistence(timeout: 5))
        shot("hands-3-moved", settle: 1)
        frame.pinch(withScale: 1.6, velocity: 1)
        shot("hands-4-larger", settle: 1)
        tap(app.buttons["pens.undo"].firstMatch)
        tap(app.buttons["pens.undo"].firstMatch)
        shot("hands-5-undone", settle: 1)
        place(0.2, 0.1).press(forDuration: 0.6, thenDragTo: place(0.6, 0.6))
        XCTAssertTrue(frame.waitForExistence(timeout: 5), "a box from an empty spot takes both lines")
        shot("hands-6-box", settle: 2)
        place(0.05, 0.75).tap()
        place(0.05, 0.75).tap()
        // An empty spot that is only swiped scrolls the paper.
        place(0.7, 0.6).press(forDuration: 0.02, thenDragTo: place(0.7, 0.3))
        XCTAssertFalse(frame.exists)
        shot("hands-7-scrolled", settle: 1)
        // The same box without a gesture.
        tap(app.buttons["document.page"].firstMatch)
        tap(app.buttons["page.everything"].firstMatch)
        XCTAssertTrue(frame.waitForExistence(timeout: 5), "a button chooses everything on the page")
        shot("hands-8-everything", settle: 1)
    }

    /// Every menu around the paper, closed by a finger that already moves the
    /// paper. After that the paper still moves, and nothing had to help: that
    /// help is off here, or it would hide who holds the paper.
    func testPaperAfterMenus() {
        launch(.landscapeLeft, .light, extra: ["-paper.staysStuck", "<true/>"])
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        let paper = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 15))
        func swipe(_ from: Double, _ to: Double, x: Double = 0.3) {
            paper.coordinate(withNormalizedOffset: CGVector(dx: x, dy: from))
                .press(forDuration: 0.02, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: x, dy: to)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        /// Where the pages are on the screen.
        func places() -> [String: CGFloat] {
            let pages = app.scrollViews.matching(NSPredicate(format: "identifier BEGINSWITH 'subjects.page.'")).allElementsBoundByIndex
            return Dictionary(pages.map { ($0.identifier, $0.frame.minY) }) { first, _ in first }
        }
        func moves(_ from: Double, _ to: Double) -> Bool {
            let before = places()
            XCTAssertFalse(before.isEmpty, "No page on the screen")
            swipe(from, to)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.2))
            return places().contains { page in before[page.key].map { abs($0 - page.value) > 30 } ?? true }
        }
        XCTAssertTrue(moves(0.75, 0.35), "The paper moves before any menu")
        func look(_ name: String, _ button: XCUIElement) {
            guard button.waitForExistence(timeout: 8), button.isHittable else { return XCTFail("No menu: \(name)") }
            for round in 1...3 {
                button.tap()
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.9))
                if round == 1 { shot("menus-\(name)", settle: 0) }
                swipe(0.7, 0.45)
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.8))
                let down = moves(0.75, 0.35), up = moves(0.35, 0.75)
                print("PAPER after \(name) \(round): \(down) \(up)")
                XCTAssertTrue(down || up, "The paper is stuck after the menu \(name), round \(round)")
            }
        }
        look("page", app.buttons["document.page"].firstMatch)
        look("more", app.buttons["subjects.document.menu"].firstMatch)
        look("add", app.buttons["notebook.add"].firstMatch)
        look("pens", app.buttons["pens.more"].firstMatch)
        tap(app.buttons["subjects.video"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any)["video.panel"].firstMatch.waitForExistence(timeout: 15))
        look("video", app.buttons["video.menu"].firstMatch)
        tap(app.buttons["video.close"].firstMatch)
        openPageMenu("subjects.second")
        let files = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'second.file.'"))
        XCTAssertTrue(files.firstMatch.waitForExistence(timeout: 10))
        tap(files.firstMatch)
        look("second", app.buttons["second.place"].firstMatch)
        tap(app.buttons["second.close"].firstMatch)
    }

    /// The pens of the app: another one, another colour, the eraser, and the
    /// same bar on a card.
    func testPens() {
        launch(.landscapeLeft, .light, extra: [
            "-subjects.allowsFinger", "<true/>", "-review_pref_ink_allows_finger", "<true/>",
            // An earlier tour puts them away, and they stay away.
            "-review_pref_ink_shows_palette", "<true/>",
        ])
        open("Reinforcement Learning")
        tap(app.buttons["subjects.add"].firstMatch)
        tap(app.buttons["New Notebook…"].firstMatch)
        let name = app.textFields["notebook.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Pens\n")
        let paper = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["pens.0"].firstMatch.waitForExistence(timeout: 10))
        shot("pens-1-bar", settle: 2)
        func line(_ y: Double) {
            paper.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: y))
                .press(forDuration: 0.05, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: y + 0.03)))
        }
        for pen in 0..<5 {
            tap(app.buttons["pens.\(pen)"].firstMatch)
            line(0.12 + Double(pen) * 0.09)
        }
        shot("pens-2-five", settle: 1)
        // The pen in the hand opens what can be changed.
        tap(app.buttons["pens.1"].firstMatch)
        tap(app.buttons["pens.1"].firstMatch)
        XCTAssertTrue(app.buttons["pens.kind.fountain"].firstMatch.waitForExistence(timeout: 5))
        shot("pens-3-options", settle: 1)
        XCTAssertTrue(app.frame.contains(app.buttons["pens.kind.fountain"].firstMatch.frame), "The panel lies below the screen")
        tap(app.buttons["pens.kind.fountain"].firstMatch)
        tap(app.buttons["pens.colour.8435C7"].firstMatch)
        app.sliders["pens.width"].firstMatch.adjust(toNormalizedSliderPosition: 0.7)
        shot("pens-4-changed", settle: 1)
        // The first line is on the paper, and it closes the panel.
        line(0.6)
        XCTAssertFalse(app.sliders["pens.width"].firstMatch.exists)
        shot("pens-5-fountain", settle: 1)
        tap(app.buttons["pens.undo"].firstMatch)
        shot("pens-6-undone", settle: 1)
        tap(app.buttons["pens.redo"].firstMatch)
        // The thinnest and the thickest line of the ball pen, one right after
        // the other, and the page still moves.
        tap(app.buttons["pens.0"].firstMatch)
        for (number, place) in [0.0, 1].enumerated() {
            tap(app.buttons["pens.0"].firstMatch)
            let slider = app.sliders["pens.width"].firstMatch
            XCTAssertTrue(slider.waitForExistence(timeout: 5))
            slider.adjust(toNormalizedSliderPosition: place)
            if number == 0 { shot("pens-6b-thinnest", settle: 1) }
            for step in 0..<3 { line(0.66 + Double(number * 3 + step) * 0.02) }
        }
        shot("pens-6c-thin-and-thick", settle: 1)
        tap(app.buttons["pens.eraser"].firstMatch)
        tap(app.buttons["pens.eraser"].firstMatch)
        shot("pens-7-eraser", settle: 1)
        tap(app.buttons["Only Where I Touch"].firstMatch)
        shot("pens-8-eraser-part", settle: 1)
        let across = paper.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
        across.press(forDuration: 0.05, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
        shot("pens-9-erased", settle: 1)
        tap(app.buttons["pens.lasso"].firstMatch)
        paper.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.1))
            .press(forDuration: 0.05, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        XCTAssertTrue(app.descendants(matching: .any)["subjects.picked.frame"].firstMatch.waitForExistence(timeout: 5))
        shot("pens-10-lasso", settle: 1)
        tap(app.buttons["subjects.loop"].firstMatch)
        shot("pens-11-ai", settle: 1)
        tap(app.buttons["pens.0"].firstMatch)
        XCTAssertFalse(app.otherElements["subjects.formulaPicker"].firstMatch.isHittable)
        tap(app.buttons["pens.more"].firstMatch)
        shot("pens-12-more", settle: 1)
        tap(app.buttons["pens.add"].firstMatch)
        shot("pens-13-added", settle: 2)
        tap(app.buttons["pens.remove"].firstMatch)
        tap(app.buttons["pens.more"].firstMatch)
        tap(app.buttons["pens.hide"].firstMatch)
        shot("pens-14-hidden", settle: 1)
        tap(app.buttons["pens.show"].firstMatch)
        XCTAssertTrue(app.buttons["pens.0"].firstMatch.waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .portrait
        shot("pens-15-upright", settle: 2)
        XCUIDevice.shared.orientation = .landscapeLeft
        tapFront("Close")

        openDeck("Machine Learning")
        tap(app.buttons["deck.study"].firstMatch)
        XCTAssertTrue(app.buttons["Show Answer"].firstMatch.waitForExistence(timeout: 20))
        let card = app.descendants(matching: .any)["review.ink.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        write(on: card, from: 0.1, to: 0.5)
        XCTAssertTrue(app.buttons["pens.0"].firstMatch.waitForExistence(timeout: 5))
        shot("pens-16-card", settle: 1)
        tap(app.buttons["Show Answer"].firstMatch)
        shot("pens-17-answer", settle: 2)
        tap(app.buttons["review.ink.menu"].firstMatch)
        XCTAssertTrue(app.buttons["pens.0"].firstMatch.waitForNonExistence(timeout: 5))
        shot("pens-18-put-away", settle: 1)
    }

    /// Draft paper and the clock.
    func testWhileIWrite() {
        launch(.landscapeLeft, .light, extra: ["-subjects.allowsFinger", "<true/>"])
        open("Reinforcement Learning")
        openFile("Policy Gradients")
        let pages = app.scrollViews["subjects.document"].firstMatch
        XCTAssertTrue(pages.waitForExistence(timeout: 15))
        tap(app.segmentedControls.buttons["Write"].firstMatch)
        openPageMenu()
        shot("while-1-menu", settle: 1)
        tap(app.buttons["subjects.draft"].firstMatch)
        let paper = app.scrollViews["subjects.paper"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        write(on: paper, from: 0.1, to: 0.6)
        openPageMenu("subjects.clock")
        shot("while-2-draft", settle: 3)
        tap(app.buttons["draft.keep"].firstMatch)
        shot("while-3-kept", settle: 1)
        tap(app.buttons["pens.more"].firstMatch)
        shot("while-3b-pens", settle: 1)
    }

    private func lookBack() {
        tap(app.buttons["subjects.document.menu"].firstMatch)
        tap(app.buttons["subjects.older"].firstMatch)
    }

    /// A number of cards until a date, and where a folder and Stats show it.
    func testGoal() {
        launch(.landscapeLeft, .light)
        openDeck("French")
        openPart("timing")
        tap(app.buttons["timing.way.goal"].firstMatch)
        shot("goal-1-new", settle: 3)
        tap(app.buttons["timing.save"].firstMatch)
        shot("goal-2-saved", settle: 3)
        XCUIDevice.shared.orientation = .portrait
        shot("goal-3-portrait", settle: 3)
        XCUIDevice.shared.orientation = .landscapeLeft
        tap(app.buttons["timing.way.automatic"].firstMatch)
        tap(app.buttons["timing.save"].firstMatch)
        shot("goal-4-back", settle: 3)
    }

    /// The first page of Progress, one day, the progress of a subject, all charts.
    func testStats() {
        launch(.landscapeLeft, .light)
        open("Progress")
        shot("stats-1-overview", settle: 6)
        let days = app.buttons["stats.days"].firstMatch
        if days.waitForExistence(timeout: 5) {
            days.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)).tap()
            shot("stats-2-day", settle: 3)
            if app.buttons["day.before"].firstMatch.isEnabled { tap(app.buttons["day.before"].firstMatch) }
            shot("stats-3-day-before", settle: 2)
            tapFront("Close")
        } else {
            XCTFail("No study days")
        }
        tap(app.buttons["stats.charts"].firstMatch)
        shot("stats-4-charts", settle: 4)
        XCUIDevice.shared.orientation = .portrait
        open("Progress")
        shot("stats-5-portrait", settle: 4)
    }

    /// In the calendar of the open folder. The time is the one of now.
    private func setExam(daysFromNow days: Int) {
        tap(app.buttons["subjects.more"].firstMatch)
        tap(app.buttons["Exam Date…"].firstMatch)
        let date = Calendar.current.date(byAdding: .day, value: days, to: .now) ?? .now
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US")
        format.dateFormat = "MMMM d"
        // The next month is behind an arrow.
        if !Calendar.current.isDate(date, equalTo: .now, toGranularity: .month) { tap(app.buttons["Next Month"].firstMatch) }
        let day = app.datePickers.buttons.matching(NSPredicate(format: "label ENDSWITH %@", format.string(from: date))).firstMatch
        if day.waitForExistence(timeout: 5) { day.tap() } else { XCTFail("No day \(format.string(from: date))") }
        tap(app.buttons["Save"].firstMatch)
    }

    /// - Parameter side: 1 for the second of two files.
    private func loop(from start: CGVector, to end: CGVector, picture: String? = nil, side: Int = 0) {
        tap(app.buttons["subjects.loop"].firstMatch)
        if let picture { shot(picture) }
        drawLoop(from: start, to: end, side: side)
    }

    /// - Parameter side: of two papers that wait for a loop.
    private func drawLoop(from start: CGVector, to end: CGVector, side: Int) {
        let picker = app.otherElements.matching(identifier: "subjects.formulaPicker").element(boundBy: side)
        guard picker.waitForExistence(timeout: 5) else {
            XCTFail("Nothing to draw the loop on")
            return
        }
        picker.coordinate(withNormalizedOffset: start)
            .press(forDuration: 0.1, thenDragTo: picker.coordinate(withNormalizedOffset: end))
    }

    /// The lasso around a piece of a slide. Its menu opens at once.
    private func lasso(from start: CGVector, to end: CGVector) {
        tap(app.buttons["pens.lasso"].firstMatch)
        let pages = app.scrollViews["subjects.document"].firstMatch
        pages.coordinate(withNormalizedOffset: start)
            .press(forDuration: 0.05, thenDragTo: pages.coordinate(withNormalizedOffset: end))
    }

    /// The same with a finger that first rests on an empty spot.
    private func hold(from start: CGVector, to end: CGVector) {
        let pages = app.scrollViews["subjects.document"].firstMatch
        pages.coordinate(withNormalizedOffset: start)
            .press(forDuration: 0.6, thenDragTo: pages.coordinate(withNormalizedOffset: end))
    }

    /// An empty card starts with the pen on an iPad.
    private func chooseTyping(_ picker: String) {
        let type = app.segmentedControls[picker].firstMatch.buttons["Type"].firstMatch
        XCTAssertTrue(type.waitForExistence(timeout: 10))
        type.tap()
    }

    private func write(on paper: XCUIElement, from left: CGFloat, to right: CGFloat) {
        for y in [0.2, 0.28] {
            paper.coordinate(withNormalizedOffset: CGVector(dx: left, dy: y))
                .press(forDuration: 0.05, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: right, dy: y + 0.02)))
        }
    }

    private func up(on paper: XCUIElement, at x: CGFloat) {
        paper.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.25))
            .press(forDuration: 0.05, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: x + 0.01, dy: 0.7)))
    }

    private func sheet(_ name: String, menu: String, item: String?, close: String = "Cancel") {
        tap(app.buttons[menu].firstMatch)
        if let item { tap(app.buttons[item].firstMatch) }
        shot("details-\(name)", settle: 2)
        tap(app.buttons[close].firstMatch)
    }

    private func tour(_ name: String, orientation: UIDeviceOrientation, appearance: XCUIDevice.Appearance = .light) {
        launch(orientation, appearance)
        shot("\(name)-1-home", settle: 2)
        open("Decks")
        shot("\(name)-1b-decks")

        openDeck("Machine Learning")
        shot("\(name)-2-deck")
        tap(app.buttons["deck.study"].firstMatch)
        if app.buttons["Show Answer"].waitForExistence(timeout: 15) {
            shot("\(name)-3-question", settle: 2)
            app.buttons["Show Answer"].tap()
            shot("\(name)-4-answer", settle: 2)
            tap(app.buttons["review.ink.menu"].firstMatch)
            shot("\(name)-5-pencil", settle: 2)
            tapFront("Close")
        } else {
            XCTFail("No card to study")
        }

        open("All Cards")
        shot("\(name)-6-all-cards", settle: 2)
        if openFirstCard() {
            shot("\(name)-7-note", settle: 2)
        }
        for tab in ["Plan", "Progress", "Decks"] {
            open(tab)
            shot("\(name)-8-\(tab.lowercased())", settle: tab == "Decks" ? 1 : 3)
        }
        open("Home")
        let settings = app.buttons["home.settings"].firstMatch
        if settings.waitForExistence(timeout: 5) { tap(settings) } else { open("Settings") }
        shot("\(name)-8-settings", settle: 1)
        print(app.debugDescription)
    }
}
