import Foundation
import UIKit
import XCTest

/// What the tours through the app have in common.
@MainActor
class TourCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = true
    }

    func launch(
        _ orientation: UIDeviceOrientation, _ appearance: XCUIDevice.Appearance, extra: [String] = []
    ) {
        XCUIDevice.shared.orientation = orientation
        XCUIDevice.shared.appearance = appearance
        app = XCUIApplication()
        app.launchArguments = [
            "-onboardingCompleted", "<true/>", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-theme.appearance", appearance == .dark ? "dark" : "light",
        ] + extra
        app.launch()
        XCTAssertTrue(app.buttons["home.quick"].firstMatch.waitForExistence(timeout: 30))
    }

    /// The places are in the bar on iPhone and in the menu at the side on
    /// iPad, which is behind a button when there is no room for it.
    func open(_ place: String) {
        // The other half of the plan.
        if place == "Progress" {
            openPlace("Plan")
            tap(app.segmentedControls["page.part"].firstMatch.buttons["Progress"].firstMatch)
            return
        }
        // They are in one place.
        let inside = ["All Cards": "library.all", "Decks": "library.all"][place]
        openPlace(inside == nil ? place : "Cards")
        guard let inside else { return }
        let button = app.buttons[inside].firstMatch
        // A page of it is still open: the same button leads to its beginning.
        if !button.waitForExistence(timeout: 3) { openPlace("Cards") }
        XCTAssertTrue(button.waitForExistence(timeout: 10), "Not at the beginning of the cards")
        if place != "Decks" { tap(button) }
    }

    private func openPlace(_ place: String) {
        let inBar = app.tabBars.buttons[place].firstMatch
        if inBar.exists, inBar.isHittable {
            inBar.tap()
        } else {
            let row = app.buttons["menu.\(place)"].firstMatch
            if !row.waitForExistence(timeout: 3) { tap(app.buttons["menu.show"].firstMatch) }
            tap(row)
        }
    }

    /// The page of a deck, from anywhere.
    func openDeck(_ name: String) {
        open("Decks")
        tapBelow(app.buttons["deck.\(name)"].firstMatch)
    }

    /// A page of the settings, from anywhere.
    func openSetting(_ name: String) {
        if !app.buttons["settings.\(name)"].firstMatch.exists { open("Settings") }
        // Some are one page further.
        let group = [
            "sync": "safety", "backups": "safety", "storage": "safety", "profiles": "safety",
            "howTo": "help", "about": "help", "templates": "review",
        ][name]
        if let group, !app.buttons["settings.\(name)"].firstMatch.exists { openSetting(group) }
        let row = app.buttons["settings.\(name)"].firstMatch
        if !row.waitForExistence(timeout: 3) { open("Settings") }
        tapBelow(row)
    }

    /// The times or the progress of the deck that is open. One of them can be
    /// open already.
    func openPart(_ part: String) {
        let row = app.descendants(matching: .any)["deck.\(part)"].firstMatch
        if !row.waitForExistence(timeout: 4) {
            // The way back can have the name of the page before.
            let names = ["Back", "BackButton", "Machine Learning", "French"]
            let ways = names.map { app.navigationBars.buttons[$0].firstMatch }
            tap(ways.first { $0.exists && $0.isHittable } ?? ways[0])
        }
        tapBelow(row)
    }

    /// Cards of the open folder go into this deck. An earlier tour may have
    /// chosen it already.
    func chooseDeck(_ deck: String = "Machine Learning") {
        tap(app.buttons["subjects.more"].firstMatch)
        let choose = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose Deck' OR label BEGINSWITH 'Change Deck'")).firstMatch
        guard choose.waitForExistence(timeout: 5) else {
            XCTFail("No way to choose a deck")
            return
        }
        choose.tap()
        tap(app.buttons[deck].firstMatch)
    }

    /// Words that a web view shows: how long they take, and that they come.
    func waitForWords(_ words: String? = nil, _ name: String) {
        let texts = app.webViews.staticTexts
        let text = (words.map { texts.matching(NSPredicate(format: "label CONTAINS %@", $0)) } ?? texts).firstMatch
        let start = Date.now
        XCTAssertTrue(text.waitForExistence(timeout: 20), "No words: \(name)")
        print("WORDS \(name) after \(Date.now.timeIntervalSince(start).formatted(.number.precision(.fractionLength(1)))) s")
    }

    func tap(_ element: XCUIElement) {
        guard element.waitForExistence(timeout: 10), element.isHittable else {
            XCTFail("Cannot tap \(element)")
            return
        }
        element.tap()
    }

    /// The one that can be reached, when the page below has the same button.
    func tapFront(_ label: String) {
        let all = app.buttons.matching(NSPredicate(format: "label == %@", label))
        guard all.firstMatch.waitForExistence(timeout: 10), let front = all.allElementsBoundByIndex.last(where: \.isHittable) else {
            XCTFail("Cannot tap \(label)")
            return
        }
        front.tap()
    }

    /// Nobody types: a keyboard would only cover the page.
    func noKeyboard(_ place: String) {
        XCTAssertFalse(app.keyboards.firstMatch.exists, "A keyboard without a reason: \(place)")
    }

    /// Something behind the three dots of an open page. How it looks has a
    /// menu of its own there.
    func openPageMenu(_ item: String? = nil, inLook: Bool = false) {
        tap(app.buttons["subjects.document.menu"].firstMatch)
        if inLook { tap(app.buttons["document.look"].firstMatch) }
        if let item { tap(app.buttons[item].firstMatch) }
    }

    /// A file of the open folder.
    func openFile(_ name: String) { tapBelow(app.buttons["file.\(name)"].firstMatch) }

    /// Something of a long page, which can be further down.
    func tapBelow(_ element: XCUIElement) {
        for _ in 0..<4 {
            if element.waitForExistence(timeout: 4), element.isHittable { break }
            app.swipeUp()
        }
        tap(element)
    }

    /// The button of the sheet on top, when the page below has the same one.
    func tapLast(_ label: String) {
        tap(app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.last ?? app.buttons[label].firstMatch)
    }

    func shot(_ name: String, settle: TimeInterval = 1) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: settle))
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        // On iPad the menu at the side has all places.
        let bar = app.tabBars.buttons["Home"].firstMatch
        if UIDevice.current.userInterfaceIdiom == .pad, bar.exists, bar.isHittable { print("BAR is back at \(name)") }
    }
}
