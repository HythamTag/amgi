//
//  PaperGrips.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// An edge of extra paper that someone can pull.
enum PaperEdge: Hashable {
    /// Between the slides and the paper beside them.
    case side(SidePaper.Side)
    /// The lower end of a page.
    case below(Int)

    fileprivate var isUpright: Bool { if case .side = self { true } else { false } }
}

/// Small handles where extra paper begins or ends. A finger pulls them, and the
/// pencil writes through them. The pages stay as they are until it is let go:
/// they are drawn anew for every size.
@MainActor
final class PaperGrips: NSObject, UIGestureRecognizerDelegate {
    /// What a place of the finger would lead to, on the screen.
    struct Ghost {
        /// The edge itself.
        var line: CGRect
        /// The extra paper there would be.
        var paper: CGRect
        /// How large it would be, or why it can't be smaller.
        var words: String?
    }

    /// Someone took hold of a handle.
    var onBegin: ((PaperEdge) -> Void)?
    var ghost: ((PaperEdge, CGPoint) -> Ghost?)?
    var onEnd: ((PaperEdge, CGPoint) -> Void)?
    /// One step without a finger, for people who use VoiceOver.
    var onStep: ((PaperEdge, _ isMore: Bool) -> Void)?
    /// Nothing came of it, so the handles belong where they were.
    var onCancel: (() -> Void)?
    var isWriting: () -> Bool = { false }

    private weak var screen: UIView?
    private var grips: [PaperEdge: GripView] = [:]
    private let pull = EdgePull()
    private let line = UIView(), paper = UIView(), sign = UILabel()
    private let tick = UISelectionFeedbackGenerator()
    private var held: PaperEdge?
    /// Where the finger came down. When a pull begins, the finger can be far
    /// from the handle already.
    private var below: (edge: PaperEdge, start: CGPoint)?
    /// From the finger to the middle of the handle.
    private var away = CGSize.zero
    private var last: Ghost?

    init(on screen: UIView, hands: [NSNumber]) {
        self.screen = screen
        super.init()
        pull.maximumNumberOfTouches = 1
        pull.allowedTouchTypes = hands
        pull.delegate = self
        pull.addTarget(self, action: #selector(pulled))
        screen.addGestureRecognizer(pull)
        sign.font = .preferredFont(forTextStyle: .headline)
        sign.textColor = .white
        sign.textAlignment = .center
        sign.clipsToBounds = true
        for view in [paper, line, sign] {
            view.isUserInteractionEnabled = false
            view.isHidden = true
            screen.addSubview(view)
        }
    }

    func colour(_ accent: UIColor) {
        line.backgroundColor = accent
        paper.backgroundColor = accent.withAlphaComponent(0.1)
        sign.backgroundColor = accent
        for grip in grips.values { grip.colour(accent, isHeld: false) }
    }

    /// - Parameters:
    ///   - places: the middle of each handle, on the screen.
    ///   - fingersDraw: then a finger on a handle would draw a line below it too,
    ///     so the handle keeps the paper out of it.
    func show(_ places: [PaperEdge: CGPoint], accent: UIColor, fingersDraw: Bool = false) {
        guard held == nil, let screen else { return }
        for (edge, grip) in grips where places[edge] == nil {
            grip.removeFromSuperview()
            grips[edge] = nil
        }
        for (edge, place) in places {
            let grip = grips[edge] ?? newGrip(edge, on: screen, accent: accent)
            if grip.center != place { grip.center = place }
            grip.isUserInteractionEnabled = fingersDraw
        }
    }

    private func newGrip(_ edge: PaperEdge, on screen: UIView, accent: UIColor) -> GripView {
        let grip = GripView(edge) { [weak self] in self?.onStep?(edge, $0) }
        grip.colour(accent, isHeld: false)
        screen.addSubview(grip)
        grips[edge] = grip
        return grip
    }

    private func edge(at place: CGPoint) -> PaperEdge? {
        let near = grips.filter { $1.frame.contains(place) }
        return near.min { distance($0.value.center, place) < distance($1.value.center, place) }?.key
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    @objc private func pulled() {
        guard let screen else { return }
        let finger = pull.location(in: screen)
        switch pull.state {
        case .began:
            guard let (edge, start) = below, let grip = grips[edge] else { return }
            held = edge
            onBegin?(edge)
            away = CGSize(width: grip.center.x - start.x, height: grip.center.y - start.y)
            grip.colour(line.backgroundColor ?? .tintColor, isHeld: true)
            tick.prepare()
            follow(finger)
        case .changed:
            follow(finger)
        case .ended:
            let edge = held
            letGo()
            if let edge { onEnd?(edge, place(of: finger)) }
        case .cancelled, .failed:
            letGo()
            onCancel?()
        default:
            break
        }
    }

    private func place(of finger: CGPoint) -> CGPoint { CGPoint(x: finger.x + away.width, y: finger.y + away.height) }

    private func follow(_ finger: CGPoint) {
        guard let edge = held, let grip = grips[edge], let new = ghost?(edge, place(of: finger)) else { return }
        // It holds on for a moment at half a page and such.
        if let last, last.line == new.line, grip.wasMoving { tick.selectionChanged() }
        grip.wasMoving = last?.line != new.line
        last = new
        line.frame = new.line
        paper.frame = new.paper
        line.isHidden = false
        paper.isHidden = false
        grip.center = edge.isUpright ? CGPoint(x: new.line.midX, y: grip.center.y) : CGPoint(x: grip.center.x, y: new.line.midY)
        screen?.bringSubviewToFront(grip)
        say(new.words, at: grip)
    }

    /// Above the handle, where no finger covers it.
    private func say(_ words: String?, at grip: UIView) {
        sign.isHidden = words == nil
        guard let words, let screen else { return }
        if sign.text != words {
            sign.text = words
            let size = sign.intrinsicContentSize
            sign.bounds.size = CGSize(width: size.width + 32, height: size.height + 16)
            sign.layer.cornerRadius = sign.bounds.height / 2
        }
        let half = sign.bounds.width / 2 + 8
        sign.center = CGPoint(x: min(max(grip.center.x, half), max(screen.bounds.width - half, half)), y: grip.center.y - 90)
        screen.bringSubviewToFront(sign)
    }

    private func letGo() {
        if let edge = held { grips[edge]?.colour(line.backgroundColor ?? .tintColor, isHeld: false) }
        held = nil
        last = nil
        line.isHidden = true
        paper.isHidden = true
        sign.isHidden = true
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizer(_ hand: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let screen, !grips.isEmpty, !isWriting(), !MapView.isPalm(touch) else { return false }
        let start = touch.location(in: screen)
        guard let edge = edge(at: start) else { return false }
        // Another finger changes nothing about the first one.
        if held == nil { below = (edge, start) }
        return true
    }

    /// Whoever takes a handle does not want to scroll, write or choose.
    func gestureRecognizer(_ hand: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { true }
}

/// Goes before everything that lies below a handle.
final class EdgePull: UIPanGestureRecognizer {}

/// A picture: the finger is found by `PaperGrips`.
private final class GripView: UIView {
    var wasMoving = false
    private let bar = UIView()
    private let onStep: (Bool) -> Void

    init(_ edge: PaperEdge, onStep: @escaping (Bool) -> Void) {
        self.onStep = onStep
        let long: CGFloat = 52, thick: CGFloat = 6, room = CGSize(width: 44, height: 96)
        let isUpright = edge.isUpright
        super.init(frame: CGRect(origin: .zero, size: isUpright ? room : CGSize(width: room.height, height: room.width)))
        isUserInteractionEnabled = false
        bar.frame = CGRect(x: 0, y: 0, width: isUpright ? thick : long, height: isUpright ? long : thick)
        bar.center = CGPoint(x: bounds.midX, y: bounds.midY)
        bar.layer.cornerRadius = thick / 2
        addSubview(bar)
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        switch edge {
        case .side(.left):
            accessibilityLabel = L("Space on the left")
            accessibilityIdentifier = "space.left"
        case .side(.right):
            accessibilityLabel = L("Space on the right")
            accessibilityIdentifier = "space.right"
        case .below(let page):
            accessibilityLabel = L("Lower end of the page")
            accessibilityIdentifier = "space.below.\(page)"
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func colour(_ accent: UIColor, isHeld: Bool) { bar.backgroundColor = isHeld ? accent : accent.withAlphaComponent(0.55) }

    override func accessibilityIncrement() { onStep(true) }
    override func accessibilityDecrement() { onStep(false) }
}
