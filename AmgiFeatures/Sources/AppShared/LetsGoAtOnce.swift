//
//  LetsGoAtOnce.swift
//  AppShared
//

package import SwiftUI
import UIKit

package extension View {
    /// For the content of a popover over paper. When it closes, the paper takes
    /// the next touch. The system would hold on to every touch until the last
    /// movement of the popover is over, and that takes about two seconds.
    func letsGoAtOnce() -> some View { background { LetsGo().accessibilityHidden(true) } }
}

private struct LetsGo: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> LetsGoController { LetsGoController() }

    func updateUIViewController(_: LetsGoController, context: Context) {}
}

private final class LetsGoController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Someone pulled it down and changed their mind.
        shown?.presentationController?.containerView?.isUserInteractionEnabled = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard let shown, shown.isBeingDismissed else { return }
        shown.presentationController?.containerView?.isUserInteractionEnabled = false
    }

    /// The whole popover that this lies in.
    private var shown: UIViewController? {
        var top: UIViewController = self
        while let parent = top.parent { top = parent }
        return top !== self && top.presentingViewController != nil ? top : nil
    }
}
