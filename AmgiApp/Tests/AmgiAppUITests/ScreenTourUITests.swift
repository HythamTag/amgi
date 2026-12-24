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

    /// The sheets and pages behind the main screens.
    func testDetails() {
        launch(.landscapeLeft, .light)
        tap(app.staticTexts["Machine Learning"].firstMatch)
        sheet("a-custom-study", menu: "More", item: "Custom Study…")
        sheet("b-deck-options", menu: "More", item: "Deck Options…")
        sheet("c-add-note", menu: "Add Note", item: nil)

        open("Browse")
        let note = app.cells.firstMatch
        if note.waitForExistence(timeout: 10), note.isHittable { note.tap() }
        sheet("d-card-info", menu: "Note actions", item: "Card Info…", close: "Done")
        sheet("e-change-deck", menu: "Note actions", item: "Change Deck…")
        sheet("f-tags", menu: "More", item: "Tags…", close: "Done")
        sheet("g-filter", menu: "Filter", item: nil, close: "Done")

        open("Settings")
        for page in ["Sync", "Review", "Card Templates", "Language Learning", "Maintenance", "About Amgi"] {
            tap(app.buttons[page].firstMatch)
            shot("details-h-\(page.lowercased().replacingOccurrences(of: " ", with: "-"))")
        }
    }

    private func sheet(_ name: String, menu: String, item: String?, close: String = "Cancel") {
        tap(app.buttons[menu].firstMatch)
        if let item { tap(app.buttons[item].firstMatch) }
        shot("details-\(name)", settle: 2)
        tap(app.buttons[close].firstMatch)
    }

    private func tour(_ name: String, orientation: UIDeviceOrientation, appearance: XCUIDevice.Appearance = .light) {
        launch(orientation, appearance)
        shot("\(name)-1-library")

        tap(app.staticTexts["Machine Learning"].firstMatch)
        shot("\(name)-2-deck")
        tap(app.buttons["deck.study"].firstMatch)
        if app.buttons["Show Answer"].waitForExistence(timeout: 15) {
            shot("\(name)-3-question", settle: 2)
            app.buttons["Show Answer"].tap()
            shot("\(name)-4-answer", settle: 2)
            tap(app.buttons["review.ink.menu"].firstMatch)
            shot("\(name)-5-pencil", settle: 2)
            tap(app.buttons["Close"].firstMatch)
        } else {
            XCTFail("No card to study")
        }

        open("Browse")
        shot("\(name)-6-browse", settle: 2)
        let note = app.cells.firstMatch
        if note.waitForExistence(timeout: 10), note.isHittable {
            note.tap()
            shot("\(name)-7-note", settle: 2)
        }
        for tab in ["Stats", "Settings", "Library"] {
            open(tab)
            shot("\(name)-8-\(tab.lowercased())", settle: tab == "Stats" ? 3 : 1)
        }
        print(app.debugDescription)
    }

    private func launch(_ orientation: UIDeviceOrientation, _ appearance: XCUIDevice.Appearance) {
        XCUIDevice.shared.orientation = orientation
        XCUIDevice.shared.appearance = appearance
        app = XCUIApplication()
        app.launchArguments = [
            "-onboardingCompleted", "<true/>", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["Machine Learning"].firstMatch.waitForExistence(timeout: 30))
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
