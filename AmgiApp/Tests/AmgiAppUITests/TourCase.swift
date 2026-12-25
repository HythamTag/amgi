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
        ] + extra
        app.launch()
        XCTAssertTrue(app.buttons["home.new"].firstMatch.waitForExistence(timeout: 30))
    }

    /// The places are in the sidebar, or in the bar when that is closed.
    func open(_ place: String) {
        let inBar = app.tabBars.buttons[place].firstMatch
        let inSidebar = app.cells.containing(.staticText, identifier: place).firstMatch
        if inBar.exists, inBar.isHittable {
            inBar.tap()
        } else if inSidebar.waitForExistence(timeout: 5), inSidebar.isHittable {
            inSidebar.tap()
        } else {
            tap(app.buttons[place].firstMatch)
        }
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
