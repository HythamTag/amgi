import SwiftUI
import Testing
import UIKit
@testable import AppShared
@testable import Handwriting

/// Right after a small window over the paper closes, the pencil writes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct PenPanelTests {
    @Observable
    final class Switch { var isOn = false }

    private struct Screen: View {
        @Bindable var state: Switch
        let letsGo: Bool

        var body: some View {
            Color.white.overlay(alignment: .bottom) {
                Color.gray.frame(width: 60, height: 60).popover(isPresented: $state.isOn) {
                    if letsGo { panel.letsGoAtOnce() } else { panel }
                }
            }
        }

        private var panel: some View { Color.yellow.frame(width: 240, height: 200).presentationCompactAdaptation(.popover) }
    }

    private func window(_ controller: UIViewController) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    /// - Returns: how long the paper gets no touch after the window closed.
    private func wait(letsGo: Bool) async throws -> Duration {
        let state = Switch(), root = UIHostingController(rootView: Screen(state: state, letsGo: letsGo))
        let window = try window(root)
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(300))
        state.isOn = true
        let clock = ContinuousClock(), opened = clock.now
        while root.presentedViewController == nil, clock.now - opened < .seconds(5) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(root.presentedViewController != nil)
        try await Task.sleep(for: .seconds(2))
        let place = CGPoint(x: 30, y: window.bounds.midY)
        func isPaper() -> Bool { window.hitTest(place, with: nil)?.isDescendant(of: root.view) == true }
        #expect(!isPaper())
        state.isOn = false
        let closed = clock.now
        while !isPaper(), clock.now - closed < .seconds(6) { try await Task.sleep(for: .milliseconds(5)) }
        return clock.now - closed
    }

    @Test func aPopoverGivesThePaperBackAtOnce() async throws {
        let plain = try await wait(letsGo: false), ours = try await wait(letsGo: true)
        print("POPOVER HOLDS THE PAPER", plain, "WITH US", ours)
        #expect(ours < .milliseconds(250))
    }

    private struct Probe: UIViewRepresentable {
        let view: UIView
        func makeUIView(context: Context) -> UIView { view }
        func updateUIView(_ view: UIView, context: Context) {}
    }

    /// It once grew down from the bar, below the edge of the screen.
    @Test(arguments: [(40.0, 100.0), (300, 230), (590, 360), (nil, 230)])
    func thePanelStandsAboveTheBar(_ middle: Double?, _ left: Double) async throws {
        let bar = UIView(), panel = UIView()
        let root = UIHostingController(rootView: Color.white.overlay(alignment: .topLeading) {
            Probe(view: bar)
                .overlay {
                    GeometryReader { _ in
                        AboveBar(middle: middle.map { CGFloat($0) }) {
                            if bar.tag == 0 { Probe(view: panel).frame(width: 340, height: 420).transition(.opacity) }
                        }
                    }
                }
                .frame(width: 600, height: 58)
                .offset(x: 100, y: 700)
        }.ignoresSafeArea())
        let window = try window(root)
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(300))
        let there = panel.convert(panel.bounds, to: nil), below = bar.convert(bar.bounds, to: nil)
        #expect(there.size == CGSize(width: 340, height: 420) && below.width == 600)
        #expect(there.maxY < below.minY && there.maxY > below.minY - 40)
        #expect(abs(there.minX - left) < 1, "\(there)")
    }

    @Test func onlyATouchBesideThePanelAndItsBarCounts() throws {
        let controller = UIViewController(), window = try window(controller)
        defer { window.isHidden = true }
        let touches = TouchElsewhere(), bar = TouchPlace.Place(), panel = TouchPlace.Place()
        bar.frame = CGRect(x: 100, y: 400, width: 300, height: 58)
        panel.frame = CGRect(x: 120, y: 100, width: 200, height: 280)
        panel.onTouch = {}
        panel.touches = touches
        for place in [bar, panel] {
            touches.add(place)
            controller.view.addSubview(place)
        }
        #expect(!touches.isElsewhere(CGPoint(x: 200, y: 200)))
        #expect(!touches.isElsewhere(CGPoint(x: 110, y: 420)))
        #expect(touches.isElsewhere(CGPoint(x: 20, y: 200)))
        #expect(touches.isElsewhere(CGPoint(x: 110, y: 200)))
        // It looks at the whole window, but only while the panel is there.
        let watches = window.gestureRecognizers?.count ?? 0
        panel.removeFromSuperview()
        #expect((window.gestureRecognizers?.count ?? 0) == watches - 1)
        #expect(touches.isElsewhere(CGPoint(x: 200, y: 200)))
    }

    @Test func thePanelKnowsItsRoom() throws {
        let controller = UIViewController(), window = try window(controller)
        defer { window.isHidden = true }
        let sheet = UIView(frame: CGRect(x: 0, y: 150, width: 400, height: 400)), touches = TouchElsewhere(), bar = TouchPlace.Place()
        sheet.clipsToBounds = true
        bar.frame = CGRect(x: 0, y: 300, width: 400, height: 58)
        sheet.addSubview(bar)
        controller.view.addSubview(sheet)
        #expect(touches.roomAbove == .infinity)
        touches.add(bar)
        #expect(touches.roomAbove == 300)
    }
}
