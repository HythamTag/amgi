import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import SubjectsFeature

@Suite("The buttons beside a chosen thing")
@MainActor
struct BesideMenuTests {
    private let screen = CGRect(x: 0, y: 24, width: 1000, height: 700)
    private let room = CGRect(x: 0, y: 80, width: 1000, height: 640)
    private let size = CGSize(width: 480, height: 60)

    private func bar(at area: CGRect) -> CGRect {
        CGRect(origin: BesideBar.origin(of: size, beside: area, in: room, screen: screen), size: size)
    }

    @Test func itLiesAboveTheThing() {
        let area = CGRect(x: 400, y: 300, width: 200, height: 80), bar = bar(at: area)
        #expect(bar.maxY == area.minY - BesideBar.gap)
        #expect(bar.midX == area.midX)
    }

    @Test func belowItWhereThereIsNoRoomAbove() {
        let area = CGRect(x: 400, y: 90, width: 200, height: 80)
        #expect(bar(at: area).minY == area.maxY + BesideBar.gap)
    }

    @Test func itStaysOnTheScreen() {
        for area in [
            CGRect(x: 0, y: 300, width: 40, height: 40), CGRect(x: 960, y: 300, width: 40, height: 40),
            // Larger than the paper on the screen, and one that is only half there.
            CGRect(x: -100, y: 0, width: 1200, height: 900), CGRect(x: 300, y: 600, width: 200, height: 400),
            CGRect(x: 300, y: -200, width: 200, height: 300),
        ] {
            let bar = bar(at: area)
            #expect(room.contains(bar), "\(area) → \(bar)")
        }
    }

    /// Every button is in sight, and a list opens from its own one.
    @Test func everythingIsInSight() throws {
        var done: [String] = []
        let elements: [UIMenuElement] = [
            UIAction(title: "Edit", image: UIImage(systemName: "pencil")) { _ in done.append("Edit") },
            UIMenu(title: "More", image: UIImage(systemName: "ellipsis"), children: [
                UIMenu(title: "Size", options: .displayInline, children: [
                    UIAction(title: "Small", state: .on) { _ in done.append("Small") }, UIAction(title: "Large") { _ in done.append("Large") },
                ]),
                UIAction(title: "Share") { _ in done.append("Share") },
                UIMenu(title: "Text", children: [UIAction(title: "Bold") { _ in done.append("Bold") }]),
            ]),
            UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in done.append("Delete") },
        ]
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768))
        func newBar() -> BesideBar {
            let bar = BesideBar(elements, tint: .blue)
            window.addSubview(bar)
            bar.place(beside: CGRect(x: 400, y: 300, width: 200, height: 60), in: window.bounds)
            return bar
        }
        var bar = newBar()
        #expect(bar.buttons.map(\.accessibilityIdentifier) == ["beside.Edit", "beside.More", "beside.Delete"])
        #expect(bar.buttons.allSatisfy { $0.configuration?.image != nil })
        bar.buttons[2].sendActions(for: .touchUpInside)
        #expect(done == ["Delete"])

        bar = newBar()
        bar.buttons[1].sendActions(for: .touchUpInside)
        let list = try #require(bar.list)
        #expect(list.rows.map(\.accessibilityIdentifier) == ["beside.Small", "beside.Large", "beside.Share", "beside.Text"])
        #expect(list.rows.map { $0.accessibilityTraits.contains(.selected) } == [true, false, false, false])
        // It hangs outside of the bar, and touches still arrive there.
        window.layoutIfNeeded()
        let middle = CGPoint(x: list.rows[2].bounds.midX, y: list.rows[2].bounds.midY)
        #expect(!bar.bounds.contains(list.rows[2].convert(middle, to: bar)))
        #expect(window.hitTest(list.rows[2].convert(middle, to: window), with: nil) === list.rows[2])
        // The same button closes it.
        bar.buttons[1].sendActions(for: .touchUpInside)
        #expect(bar.list == nil)
        bar.buttons[1].sendActions(for: .touchUpInside)
        bar.list?.rows[3].sendActions(for: .touchUpInside)
        #expect(bar.list?.rows.map(\.accessibilityIdentifier) == ["beside.Bold"])
        bar.list?.rows[0].sendActions(for: .touchUpInside)
        #expect(done == ["Delete", "Bold"])
    }

    /// Three short ones, such as left, middle and right, lie beside each other.
    @Test func shortOnesLieInARow() {
        let sides = TextSide.menu(.centre) { _ in }, below = UIAction(title: "Below") { _ in }
        let list = BesideList(UIMenu(children: [sides, below]), tint: .blue, onChoose: { _ in }, onOpen: { _ in })
        list.frame = CGRect(origin: .zero, size: list.wholeSize)
        list.layoutIfNeeded()
        let places = list.rows.map { $0.convert($0.bounds, to: list) }
        #expect(places.count == 4)
        #expect(Set(places[0..<3].map(\.minY)).count == 1 && places[0].maxX <= places[1].minX && places[1].maxX <= places[2].minX)
        #expect(places[3].minY >= places[0].maxY && places.allSatisfy { list.bounds.contains($0) && $0.width > 44 })
        #expect(list.rows.map { $0.accessibilityTraits.contains(.selected) } == [false, true, false, false])
    }

    /// The list stays on the screen, and it doesn't cover the bar.
    @Test func theListFindsItsPlace() {
        let screen = CGRect(x: 0, y: 0, width: 1024, height: 768), bar = CGRect(x: 300, y: 200, width: 400, height: 58)
        for height in [100.0, 300, 480, 2000] {
            for x in [10.0, 500, 1020] {
                for isUpFirst in [true, false] {
                    let list = BesideBar.listFrame(
                        of: CGSize(width: 240, height: height), at: x, bar: bar, isUpFirst: isUpFirst, screen: screen
                    )
                    #expect(screen.contains(list), "\(list)")
                    #expect(!list.intersects(bar), "\(list)")
                }
            }
        }
        let small = CGSize(width: 240, height: 100)
        #expect(BesideBar.listFrame(of: small, at: 500, bar: bar, isUpFirst: true, screen: screen).maxY < bar.minY)
        #expect(BesideBar.listFrame(of: small, at: 500, bar: bar, isUpFirst: false, screen: screen).minY > bar.maxY)
    }
}
