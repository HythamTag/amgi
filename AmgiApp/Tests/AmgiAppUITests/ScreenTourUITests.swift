import XCTest

/// Walks through the main screens and keeps a picture of each, so that a
/// design change can be compared with the version before it. Run it on a
/// simulator that holds `Tests/Fixtures/demo.anki2`.
@MainActor
final class ScreenTourUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = true
    }

    func testLandscape() { tour("landscape", orientation: .landscapeLeft) }
    func testPortrait() { tour("portrait", orientation: .portrait) }
    func testDark() { tour("dark", orientation: .landscapeLeft, appearance: .dark) }

    private func tour(_ name: String, orientation: UIDeviceOrientation, appearance: XCUIDevice.Appearance = .light) {
        XCUIDevice.shared.orientation = orientation
        XCUIDevice.shared.appearance = appearance
        app = XCUIApplication()
        app.launchArguments = [
            "-onboardingCompleted", "<true/>", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()

        XCTAssertTrue(app.staticTexts["Machine Learning"].firstMatch.waitForExistence(timeout: 30))
        shot("\(name)-1-library")

        tap(app.staticTexts["Machine Learning"].firstMatch)
        shot("\(name)-2-deck")
        let study = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Study'")).allElementsBoundByIndex
            .last { $0.isHittable && $0.frame.minY > 100 }
        if let study {
            study.tap()
            if app.buttons["Show Answer"].waitForExistence(timeout: 15) {
                shot("\(name)-3-question", settle: 2)
                app.buttons["Show Answer"].tap()
                shot("\(name)-4-answer", settle: 2)
                let writing = app.buttons["review.ink.menu"]
                if writing.exists {
                    writing.tap()
                    shot("\(name)-5-pencil", settle: 2)
                }
                app.buttons["Close"].firstMatch.tap()
            }
        } else {
            XCTFail("No study button")
        }

        for tab in ["Study", "Stats", "Settings"] {
            open(tab)
            shot("\(name)-6-\(tab.lowercased())", settle: tab == "Stats" ? 3 : 1)
        }
        if app.buttons["Browse"].firstMatch.exists {
            open("Browse")
            shot("\(name)-7-browse", settle: 2)
        }
        print(app.debugDescription)
    }

    private func open(_ tab: String) {
        let inBar = app.tabBars.buttons[tab].firstMatch
        tap(inBar.exists ? inBar : app.buttons[tab].firstMatch)
    }

    private func tap(_ element: XCUIElement) {
        guard element.waitForExistence(timeout: 10), element.isHittable else {
            XCTFail("Cannot tap \(element)")
            return
        }
        element.tap()
    }

    private func shot(_ name: String, settle: TimeInterval = 1) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: settle))
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
