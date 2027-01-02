//
//  ItemTextView.swift
//  SubjectsFeature
//

import Handwriting
import Theme
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Changes the words of an item right on its page, with a bar above the
/// keyboard.
final class ItemTextView: UITextView, UITextViewDelegate {
    var onChange: ((TypedText) -> Void)?
    /// Done, Escape or touching the editor with the pencil.
    var onEnd: (() -> Void)?
    var onFocusLost: (() -> Void)?
    /// The pencil is close: its line belongs to the paper below.
    var letsPass = false
    /// Asks for a new formula, or for another one instead of an old one.
    var onFormula: ((TypedText.Formula?, TypedText.Place) -> Void)?
    /// Turns pasted Markdown into words with their look.
    var onPasteMarkdown: (@MainActor (AnswerText, String) async -> TypedText)?

    private(set) var value: TypedText
    private var look: TypedLook
    private var history = TypingHistory()
    /// What the next change starts from.
    private var before: (step: TypingHistory.Step, change: TypingHistory.Change)?
    private let bold = UIBarButtonItem()
    private let italic = UIBarButtonItem()

    /// Without a place the cursor is behind the last letter.
    init(_ value: TypedText, look: TypedLook, cursor: TypedText.Place? = nil) {
        self.value = value
        self.look = look
        super.init(frame: .zero, textContainer: nil)
        isScrollEnabled = false
        backgroundColor = .clear
        textContainer.lineFragmentPadding = 0
        // Quotes and dashes stay as they were typed: this can be a formula.
        smartQuotesType = .no
        smartDashesType = .no
        delegate = self
        layer.borderWidth = 2
        layer.cornerRadius = 6
        accessibilityIdentifier = "subjects.item.text"
        accessibilityLabel = L("Text")
        inputAccessoryView = makeBar()
        let pen = PenTouch(target: self, action: #selector(penCame))
        addGestureRecognizer(pen)
        addInteraction(UIScribbleInteraction(delegate: self))
        draw(value, cursor: cursor.map(value.offset) ?? value.shown.utf16.count)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func penCame() { onEnd?() }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { !letsPass && super.point(inside: point, with: event) }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        layer.borderColor = tintColor.cgColor
    }

    /// After a zoom the letters have another size.
    func show(scale: CGFloat, width: CGFloat) {
        guard scale != look.scale || (width != look.width && !value.formulas.isEmpty) else { return }
        look.scale = scale
        look.width = width
        draw(value, cursor: selectedRange.location)
    }

    /// Words that were changed outside, such as by a new formula.
    func show(_ new: TypedText, cursor: TypedText.Place) {
        guard new != value else { return }
        history.note(now, .other)
        draw(new, cursor: new.offset(of: cursor))
    }

    /// Another font, size or side for all of it.
    func change(_ new: TypedText) { replace(with: new, cursor: selectedRange.location) }

    // MARK: Undo

    /// The one of the system would not know the signs of a list.
    override var undoManager: UndoManager? { nil }

    private var now: TypingHistory.Step { .init(text: value, cursor: selectedRange.location) }

    /// A change that is not a typed letter.
    private func replace(with new: TypedText, cursor: Int) {
        history.note(now, .other)
        draw(new, cursor: cursor)
        onChange?(value)
    }

    @objc func undoTyping() { go(to: history.undo(from: now)) }
    @objc func redoTyping() { go(to: history.redo(from: now)) }

    private func go(to step: TypingHistory.Step?) {
        guard let step else { return }
        draw(step.text, cursor: step.cursor)
        onChange?(value)
    }

    // MARK: Keyboard

    override var keyCommands: [UIKeyCommand]? {
        let own = [
            UIKeyCommand(input: "z", modifierFlags: .command, action: #selector(undoTyping)),
            UIKeyCommand(input: "z", modifierFlags: [.command, .shift], action: #selector(redoTyping)),
            UIKeyCommand(input: "b", modifierFlags: .command, action: #selector(toggleBold)),
            UIKeyCommand(input: "i", modifierFlags: .command, action: #selector(toggleItalic)),
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(end)),
        ]
        for command in own { command.wantsPriorityOverSystemBehavior = true }
        return (super.keyCommands ?? []) + own
    }

    /// Markdown from another app gets its look instead of showing its signs.
    override func paste(_ sender: Any?) {
        guard markedTextRange == nil, let onPasteMarkdown, let words = UIPasteboard.general.string, !words.isEmpty else {
            return super.paste(sender)
        }
        let answer = MarkdownText.parse(words)
        guard MarkdownText.isRich(answer) else { return super.paste(sender) }
        Task { [weak self] in
            let text = await onPasteMarkdown(answer, words)
            guard let self, self.isFirstResponder else { return }
            let length = self.textStorage.length, location = min(self.selectedRange.location, length)
            let range = NSRange(location: location, length: min(self.selectedRange.length, length - location))
            let (new, cursor) = self.value.inserting(text, at: range)
            self.replace(with: new, cursor: cursor)
        }
    }

    @objc private func toggleBold() { toggle(isBold: true) }
    @objc private func toggleItalic() { toggle(isBold: false) }
    @objc private func end() {
        if let onEnd { onEnd() } else { resignFirstResponder() }
    }

    private func draw(_ new: TypedText, cursor: Int) {
        value = new
        textContainerInset = UIEdgeInsets(
            top: PageItem.padding * look.scale, left: PageItem.padding * look.scale, bottom: 0, right: PageItem.padding * look.scale
        )
        attributedText = new.attributed(look)
        selectedRange = NSRange(location: min(max(cursor, 0), textStorage.length), length: 0)
        setTyping()
    }

    /// New letters look like their line. An empty one has no letters to copy
    /// the look from.
    private func setTyping() {
        guard selectedRange.length == 0 else { return updateBar() }
        let place = value.place(at: selectedRange.location)
        let line = value.lines.indices.contains(place.line) ? value.lines[place.line] : TypedText.Line()
        let before = line.split(at: place.offset).head.last ?? line.parts.first
        typingAttributes = value.attributes(
            line.style, isBold: before?.isBold ?? false, isItalic: before?.isItalic ?? false,
            isCode: before?.isCode ?? false, link: before?.link, look
        )
        updateBar()
    }

    // MARK: Styles

    private func setStyle(_ style: TypedText.LineStyle) {
        let from = value.place(at: selectedRange.location), to = value.place(at: NSMaxRange(selectedRange))
        var new = value
        new.toggle(style, in: from.line...max(to.line, from.line))
        replace(with: new, cursor: new.offset(of: to))
    }

    private func toggle(isBold: Bool) {
        let isOn = isBold ? bold.isSelected : italic.isSelected
        guard selectedRange.length > 0 else {
            let place = value.place(at: selectedRange.location)
            let style = value.lines.indices.contains(place.line) ? value.lines[place.line].style : .text
            typingAttributes = value.attributes(
                style, isBold: isBold ? !isOn : bold.isSelected, isItalic: isBold ? italic.isSelected : !isOn, look
            )
            return updateBar()
        }
        let chosen = selectedRange
        replace(with: value.with(isBold: isBold ? !isOn : nil, isItalic: isBold ? nil : !isOn, in: chosen), cursor: chosen.location)
        selectedRange = chosen
    }

    private func updateBar() {
        let look = selectedRange.length > 0
            ? textStorage.attributes(at: selectedRange.location, effectiveRange: nil) : typingAttributes
        bold.isSelected = TypedText.isBold(look)
        italic.isSelected = TypedText.isItalic(look)
    }

    private func makeBar() -> UIView {
        let styles = [
            (TypedText.LineStyle.heading, L("Heading"), "textformat.size.larger"), (.bullet, L("List"), "list.bullet"),
            (.number, L("Numbered List"), "list.number"),
        ].map { style, title, symbol in
            UIBarButtonItem(primaryAction: UIAction(title: title, image: UIImage(systemName: symbol)) { [weak self] _ in self?.setStyle(style) })
        }
        bold.primaryAction = UIAction(title: L("Bold"), image: UIImage(systemName: "bold")) { [weak self] _ in self?.toggleBold() }
        italic.primaryAction = UIAction(title: L("Italic"), image: UIImage(systemName: "italic")) { [weak self] _ in self?.toggleItalic() }
        let look = UIBarButtonItem(title: L("Text"), image: UIImage(systemName: "textformat"), menu: UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] done in done(self?.lookChoices ?? []) },
        ]))
        let formula = UIBarButtonItem(primaryAction: UIAction(title: L("Formula…"), image: UIImage(systemName: "function")) { [weak self] _ in
            self?.askForFormula()
        })
        formula.accessibilityIdentifier = "subjects.item.formula"
        let end = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.end() })
        end.accessibilityIdentifier = "subjects.item.done"
        let bar = OpenBar(frame: CGRect(x: 0, y: 0, width: 400, height: 50))
        bar.autoresizingMask = .flexibleWidth
        bar.items = styles + [bold, italic, look, formula, .flexibleSpace(), end]
        return bar
    }

    private var lookChoices: [UIMenuElement] {
        LettersMenu.elements(for: value) { [weak self] in self?.change($0) }
    }

    // MARK: Formulas

    /// With the cursor at a formula it is about that one.
    private func askForFormula() {
        let place = value.place(at: NSMaxRange(selectedRange))
        if let old = value.formula(at: place) { onFormula?(old.formula, old.end) } else { onFormula?(nil, place) }
    }

    // MARK: UITextViewDelegate

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        let place = value.place(at: range.location)
        guard value.lines.indices.contains(place.line) else { return true }
        let style = value.lines[place.line].style
        if text == "\n", range.length == 0, style != .text {
            var new = value
            let next = new.breakLine(at: place)
            replace(with: new, cursor: new.offset(of: next))
            return false
        }
        // Back in front of the first letter of a list: the sign goes, and the
        // words stay.
        if text.isEmpty, range.length == 1, style.isList,
           NSMaxRange(range) == value.offset(of: TypedText.Place(line: place.line, offset: 0)) {
            var new = value
            new.lines[place.line].style = .text
            replace(with: new, cursor: new.offset(of: TypedText.Place(line: place.line, offset: 0)))
            return false
        }
        before = (.init(text: value, cursor: NSMaxRange(range)), .init(text, instead: range.length))
        return true
    }

    func textViewDidChange(_ textView: UITextView) {
        guard markedTextRange == nil else { return }
        let read = TypedText(textStorage, like: value, scale: look.scale)
        let isList = read.signs.contains { !$0.isEmpty }
        let looksRight = read.shown == textStorage.string
        if read != value { history.note(before?.step ?? .init(text: value, cursor: selectedRange.location), before?.change ?? .other) }
        before = nil
        value = read
        // A new number, or a sign that someone typed, needs its look.
        if isList, !looksRight { draw(read, cursor: read.offset(of: read.place(at: selectedRange.location))) }
        onChange?(value)
    }

    func textViewDidChangeSelection(_ textView: UITextView) { updateBar() }

    func textViewDidEndEditing(_ textView: UITextView) { onFocusLost?() }
}

/// The groups of buttons float above the keyboard. Between them the page can
/// be seen, so a touch there is for the page.
private final class OpenBar: UIToolbar {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event), hit !== self else { return nil }
        // What is as wide as the bar only holds the groups.
        return hit is UIControl || hit.bounds.width < bounds.width * 0.9 ? hit : nil
    }
}

extension ItemTextView: UIScribbleInteractionDelegate {
    func scribbleInteraction(_: UIScribbleInteraction, shouldBeginAt _: CGPoint) -> Bool { false }
}

/// Hears that the pencil came down.
final class PenTouch: UIGestureRecognizer {
    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { state = .ended }
}
