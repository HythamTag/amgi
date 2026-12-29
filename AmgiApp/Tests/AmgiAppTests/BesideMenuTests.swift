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
    @Test func everythingIsInSight() {
        var done: [String] = []
        let bar = BesideBar([
            UIAction(title: "Edit", image: UIImage(systemName: "pencil")) { _ in done.append("Edit") },
            UIMenu(title: "More", image: UIImage(systemName: "ellipsis"), children: [UIAction(title: "Share") { _ in done.append("Share") }]),
            UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in done.append("Delete") },
        ], tint: .blue)
        #expect(bar.buttons.map(\.accessibilityIdentifier) == ["beside.Edit", "beside.More", "beside.Delete"])
        #expect(bar.buttons.allSatisfy { $0.configuration?.image != nil })
        #expect(bar.buttons.map { $0.menu != nil } == [false, true, false])
        bar.buttons[2].sendActions(for: .touchUpInside)
        #expect(done == ["Delete"])
        (bar.buttons[1].menu?.children.first as? UIAction)?.performWithSender(nil, target: nil)
        #expect(done == ["Delete", "Share"])
    }
}
