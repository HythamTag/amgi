import XCTest

/// The same app on an iPhone, which is also how it looks in a narrow window
/// of an iPad.
@MainActor
final class PhoneTourUITests: TourCase {
    func testPlaces() {
        launch(.portrait, .light)
        shot("phone-1-home", settle: 3)
        app.swipeUp()
        shot("phone-2-home-below")
        for place in ["Plan", "All Cards", "Stats", "Decks"] where app.tabBars.buttons[place].firstMatch.exists {
            open(place)
            shot("phone-3-\(place.lowercased())", settle: 3)
        }
        open("Home")
        app.swipeDown()
        tap(app.buttons["home.settings"].firstMatch)
        shot("phone-4-settings", settle: 2)
    }

    func testFolderAndSlides() {
        launch(.portrait, .light)
        let folder = app.descendants(matching: .any)["home.folder.Reinforcement Learning"].firstMatch
        tap(folder)
        shot("phone-5-folder", settle: 2)
        tap(app.staticTexts["Policy Gradients"].firstMatch)
        XCTAssertTrue(app.scrollViews["subjects.document"].firstMatch.waitForExistence(timeout: 15))
        shot("phone-6-slides", settle: 3)
        tap(app.buttons["subjects.document.menu"].firstMatch)
        shot("phone-7-menu", settle: 2)
    }

    func testStudy() {
        launch(.portrait, .dark)
        open("Decks")
        tap(app.staticTexts["Machine Learning"].firstMatch)
        shot("phone-8-deck", settle: 2)
        tap(app.buttons["deck.study"].firstMatch)
        XCTAssertTrue(app.buttons["Show Answer"].waitForExistence(timeout: 15))
        shot("phone-9-question", settle: 2)
        tap(app.buttons["Show Answer"].firstMatch)
        shot("phone-10-answer", settle: 2)
    }
}
