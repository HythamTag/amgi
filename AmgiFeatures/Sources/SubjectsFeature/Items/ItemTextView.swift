//
//  ItemTextView.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// Changes the words of an item right on its page, with a bar above the
/// keyboard.
final class ItemTextView: UITextView, UITextViewDelegate {
    var onChange: ((TypedText) -> Void)?
    var onEnd: (() -> Void)?

    private(set) var value: TypedText
    private var colour: UIColor
    private var scale: CGFloat
    private var history = TypingHistory()
    /// What the next change starts from.
    private var before: (step: TypingHistory.Step, change: TypingHistory.Change)?
    private let bold = UIBarButtonItem()
    private let italic = UIBarButtonItem()

    init(_ value: TypedText, colour: UIColor, scale: CGFloat) {
        self.value = value
        self.colour = colour
        self.scale = scale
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
        draw(value, cursor: value.shown.utf16.count)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        layer.borderColor = tintColor.cgColor
    }

    /// After a zoom the letters have another size.
    func show(scale new: CGFloat) {
        guard new != scale else { return }
        scale = new
        draw(value, cursor: selectedRange.location)
    }

    func change(size: Double? = nil, font: TypedText.Font? = nil) {
        var new = value
        new.size = size ?? value.size
        new.font = font ?? value.font
        replace(with: new, cursor: selectedRange.location)
    }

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

    @objc private func toggleBold() { toggle(isBold: true) }
    @objc private func toggleItalic() { toggle(isBold: false) }
    @objc private func end() { resignFirstResponder() }

    private func draw(_ new: TypedText, cursor: Int) {
        value = new
        textContainerInset = UIEdgeInsets(
            top: PageItem.padding * scale, left: PageItem.padding * scale, bottom: 0, right: PageItem.padding * scale
        )
        attributedText = new.attributed(scale: scale, colour: colour)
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
            line.style, isBold: before?.isBold ?? false, isItalic: before?.isItalic ?? false, scale: scale, colour: colour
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
                style, isBold: isBold ? !isOn : bold.isSelected, isItalic: isBold ? italic.isSelected : !isOn, scale: scale, colour: colour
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
        let traits = (look[.font] as? UIFont)?.fontDescriptor.symbolicTraits ?? []
        bold.isSelected = traits.contains(.traitBold)
        italic.isSelected = traits.contains(.traitItalic) || look[.obliqueness] != nil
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
        let look = UIBarButtonItem(title: L("Letters"), image: UIImage(systemName: "textformat"), menu: UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] done in done(self?.lookChoices ?? []) },
        ]))
        let end = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.end() })
        end.accessibilityIdentifier = "subjects.item.done"
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 400, height: 50))
        bar.autoresizingMask = .flexibleWidth
        bar.items = styles + [bold, italic, look, .flexibleSpace(), end]
        return bar
    }

    private var lookChoices: [UIMenuElement] {
        let names = [L("Small"), L("Normal"), L("Large"), L("Very Large")]
        let sizes = zip(TypedText.sizes, names).map { size, name in
            UIAction(title: name, state: value.size == size ? .on : .off) { [weak self] _ in self?.change(size: size) }
        }
        let fonts = [(TypedText.Font.print, L("Clear Letters")), (.hand, L("Like Handwriting"))].map { font, name in
            UIAction(title: name, state: value.font == font ? .on : .off) { [weak self] _ in self?.change(font: font) }
        }
        return [UIMenu(title: L("Size"), options: .displayInline, children: sizes), UIMenu(title: L("Font"), options: .displayInline, children: fonts)]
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
        let read = TypedText(textStorage, like: value, scale: scale)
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

    func textViewDidEndEditing(_ textView: UITextView) { onEnd?() }
}
