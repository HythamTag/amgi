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
        // On an iPhone the buttons for new things can be below the edge, and
        // what is not in sight yet is not there.
        let first = UIDevice.current.userInterfaceIdiom == .phone ? "home.settings" : "home.quick"
        XCTAssertTrue(app.buttons[first].firstMatch.waitForExistence(timeout: 30))
    }

    /// The places are in the bar on iPhone and in the menu at the side on
    /// iPad, which is behind a button when there is no room for it.
    func open(_ place: String) {
        // The other half of the plan.
        if place == "Progress" {
            openPlace("Plan")
            let part = app.segmentedControls["page.part"].firstMatch.buttons["Progress"].firstMatch
            // A page of it is still open: the same button leads to its beginning.
            if !part.waitForExistence(timeout: 3) { openPlace("Plan") }
            tap(part)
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

    /// One line through all of these places, without lifting the finger. They
    /// are parts of the paper, from 0 to 1.
    /// - Parameter hold: seconds that the finger stands still at the end.
    func draw(_ places: [(Double, Double)], on paper: XCUIElement, seconds: Double = 0.9, hold: Double = 0) {
        let frame = paper.frame, page = app.frame
        FingerLine.send(places.map { x, y in
            let point = CGPoint(x: frame.minX + frame.width * x, y: frame.minY + frame.height * y)
            // The iPad counts from the corner of an upright screen.
            return page.width > page.height ? CGPoint(x: page.height - point.y, y: point.x) : point
        }, seconds: seconds, hold: hold)
    }

    func tap(_ element: XCUIElement) {
        guard canBeReached(element) else {
            XCTFail("Cannot tap \(element)")
            return
        }
        element.tap()
    }

    /// A sheet in front of it may still be on its way out.
    private func canBeReached(_ element: XCUIElement) -> Bool {
        guard element.waitForExistence(timeout: 10) else { return false }
        for _ in 0..<12 {
            if element.isHittable { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return element.isHittable
    }

    /// Something that takes a moment and has no sign of its own.
    func wait(_ what: String, seconds: TimeInterval = 10, until isThere: () -> Bool) {
        let end = Date(timeIntervalSinceNow: seconds)
        while !isThere(), Date.now < end { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3)) }
        XCTAssertTrue(isThere(), what)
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
        if inLook {
            let look = app.buttons["document.look"].firstMatch
            tap(look)
            // A long menu can move under the finger instead of opening the next.
            if let item, !app.buttons[item].firstMatch.waitForExistence(timeout: 4) { tap(look) }
        }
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

/// XCTest itself only drags from one place to another. A loop or a scribble
/// needs the events that it makes of a drag.
@MainActor
private enum FingerLine {
    private typealias Begin = @convention(c) (UnsafeRawPointer, Selector, CGPoint, Double) -> UnsafeRawPointer?
    private typealias Move = @convention(c) (AnyObject, Selector, CGPoint, Double) -> Void
    private typealias Lift = @convention(c) (AnyObject, Selector, Double) -> Void
    private typealias Name = @convention(c) (UnsafeRawPointer, Selector, NSString, Int) -> UnsafeRawPointer?
    private typealias Add = @convention(c) (AnyObject, Selector, AnyObject) -> Void
    private typealias Done = @convention(block) @Sendable (ObjCBool, NSError?) -> Void
    private typealias Send = @convention(c) (AnyObject, Selector, AnyObject, @escaping Done) -> Void

    static func send(_ corners: [CGPoint], seconds: Double, hold: Double) {
        let places = steps(corners)
        guard let first = places.first, let last = places.last,
              let paths: AnyClass = NSClassFromString("XCPointerEventPath"), let records: AnyClass = NSClassFromString("XCSynthesizedEventRecord"),
              let sender = XCUIDevice.shared.value(forKey: "eventSynthesizer") as? NSObject,
              let begin = method("initForTouchAtPoint:offset:", of: paths, as: Begin.self), let move = method("moveToPoint:atOffset:", of: paths, as: Move.self),
              let lift = method("liftUpAtOffset:", of: paths, as: Lift.self), let name = method("initWithName:interfaceOrientation:", of: records, as: Name.self),
              let add = method("addPointerEventPath:", of: records, as: Add.self),
              let send = method("synthesizeEvent:completion:", of: type(of: sender), as: Send.self),
              let path = make(paths, { begin.call($0, begin.name, first, 0) }), let record = make(records, { name.call($0, name.name, "line", 1) })
        else {
            XCTFail("This XCTest cannot draw a line")
            return
        }
        for (number, place) in places.enumerated().dropFirst() { move.call(path, move.name, place, seconds * Double(number) / Double(places.count - 1)) }
        // A finger that stands still trembles.
        if hold > 0 { move.call(path, move.name, CGPoint(x: last.x + 0.5, y: last.y), seconds + hold) }
        lift.call(path, lift.name, seconds + hold + 0.02)
        add.call(record, add.name, path)
        let done = XCTestExpectation(description: "The line is drawn")
        send.call(sender, send.name, record) { _, error in
            if let error { XCTFail("No line: \(error.localizedDescription)") }
            done.fulfill()
        }
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: seconds + hold + 20), .completed)
    }

    /// A point every six, as a finger leaves them.
    private static func steps(_ corners: [CGPoint]) -> [CGPoint] {
        var places = Array(corners.prefix(1))
        for (from, to) in zip(corners, corners.dropFirst()) {
            let count = max(Int(hypot(to.x - from.x, to.y - from.y) / 6), 1)
            for step in 1...count {
                let part = CGFloat(step) / CGFloat(count)
                places.append(CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
            }
        }
        return places
    }

    private static func method<T>(_ name: String, of kind: AnyClass, as: T.Type) -> (name: Selector, call: T)? {
        let selector = NSSelectorFromString(name)
        return class_getInstanceMethod(kind, selector).map { (selector, unsafeBitCast(method_getImplementation($0), to: T.self)) }
    }

    /// What begins with “init” takes the new object and gives one back.
    private static func make(_ kind: AnyClass, _ begin: (UnsafeRawPointer) -> UnsafeRawPointer?) -> AnyObject? {
        guard let new = class_createInstance(kind, 0) as AnyObject? else { return nil }
        return begin(Unmanaged.passRetained(new).toOpaque()).map { Unmanaged<AnyObject>.fromOpaque($0).takeRetainedValue() }
    }
}
