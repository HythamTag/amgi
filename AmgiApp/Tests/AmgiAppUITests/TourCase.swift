import Foundation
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
        XCTAssertTrue(app.buttons["home.new"].firstMatch.waitForExistence(timeout: 30))
    }

    /// The places are in the bar on iPhone and in the menu at the side on
    /// iPad, which is behind a button when there is no room for it.
    func open(_ place: String) {
        // Both are in one place.
        let allCards = place == "All Cards", place = ["Decks", "All Cards"].contains(place) ? "Cards" : place
        let inBar = app.tabBars.buttons[place].firstMatch
        if inBar.exists, inBar.isHittable {
            inBar.tap()
        } else {
            let row = app.buttons["menu.\(place)"].firstMatch
            if !row.waitForExistence(timeout: 3) { tap(app.buttons["menu.show"].firstMatch) }
            tap(row)
        }
        if allCards { tap(app.descendants(matching: .any)["library.all"].firstMatch) }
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

    func tap(_ element: XCUIElement) {
        guard element.waitForExistence(timeout: 10), element.isHittable else {
            XCTFail("Cannot tap \(element)")
            return
        }
        element.tap()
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
    }
}
