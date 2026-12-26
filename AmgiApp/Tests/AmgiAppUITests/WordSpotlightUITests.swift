import Foundation
import XCTest

@MainActor
final class WordSpotlightUITests: XCTestCase {
    func testSettingsEntryRequiresConfirmedSource() {
        let app = launchApp()
        // On iPhone Settings is a button on Home.
        let onHome = app.buttons["home.settings"].firstMatch
        let isPhone = onHome.waitForExistence(timeout: 10)
        let show = app.buttons["menu.show"].firstMatch
        if !isPhone, show.exists { show.tap() }
        let settings = isPhone ? onHome : app.buttons["menu.Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let language = app.buttons["settings.language"]
        XCTAssertTrue(language.waitForExistence(timeout: 10))
        language.tap()
        let spotlight = app.buttons["settings.wordSpotlight"]
        XCTAssertTrue(spotlight.waitForExistence(timeout: 10))
        for _ in 0..<6 {
            if spotlight.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(spotlight.isHittable)
        spotlight.tap()
        let deck = app.buttons["wordSpotlight.deck"]
        XCTAssertTrue(deck.waitForExistence(timeout: 10))
        deck.tap()
        let noDeck = app.buttons["Choose a deck"].firstMatch
        XCTAssertTrue(noDeck.waitForExistence(timeout: 5))
        noDeck.tap()
        let save = app.buttons["wordSpotlight.saveSource"]
        XCTAssertTrue(save.exists)
        XCTAssertFalse(save.isEnabled)
    }

    func testWidgetSettingsLinkOpensAndDismissesSettings() {
        let app = launchApp()
        app.open(URL(string: "amgi://word-settings")!)
        XCTAssertTrue(app.buttons["wordSpotlight.deck"].waitForExistence(timeout: 10))
        let done = app.buttons["wordSpotlight.dismiss"]
        XCTAssertTrue(done.exists)
        done.tap()
        XCTAssertTrue(app.navigationBars["Word of the Day"].waitForNonExistence(timeout: 5))
    }

    func testForeignProfileWordLinkShowsUnavailableState() {
        let app = launchApp()
        let foreignProfile = UUID().uuidString
        app.open(URL(string: "amgi://word?profile=\(foreignProfile)&note=42")!)
        XCTAssertTrue(app.staticTexts["This Word Is Gone"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Next Word"].exists)
        XCTAssertTrue(app.buttons["wordSpotlight.dismiss"].exists)
    }

    private func launchApp() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        // @Shared(.appStorage) reads a Bool, and the argument domain only yields one from plist syntax, not "YES".
        app.launchArguments = ["-onboardingCompleted", "<true/>", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }
}
