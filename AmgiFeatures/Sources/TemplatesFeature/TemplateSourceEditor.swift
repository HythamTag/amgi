//
//  TemplateSourceEditor.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 29.04.2026.
//

import Theme
import SwiftUI

#if canImport(UIKit)
import UIKit

struct TemplateSourceEditor: UIViewRepresentable {
    @Binding var text: String

    let fieldNames: [String]
    let snippets: [String]
    var fontSize: Double = 14.0
    var fontFamilyRaw: String = "Menlo"

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.isEditable = true
        textView.isSelectable = true
        textView.isScrollEnabled = true
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 0, bottom: 12, right: 0)
        textView.textContainer.lineFragmentPadding = 0
        textView.font = resolveFont()
        // UIKit context: no SwiftUI environment access, fall back to system label color.
        textView.textColor = UIColor.label
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.smartDashesType = .no
        textView.smartQuotesType = .no
        textView.spellCheckingType = .no
        textView.keyboardDismissMode = .interactive
        textView.alwaysBounceVertical = true
        textView.isFindInteractionEnabled = true
        textView.text = text

        context.coordinator.attach(textView: textView)
        context.coordinator.lastValue = text
        context.coordinator.configureAccessoryView(
            fieldNames: fieldNames,
            snippets: snippets
        )
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        // CRITICAL: Update the coordinator's binding reference on every render so it always
        // points to the currently active tab's binding (front/back/css). makeCoordinator()
        // runs only once, so without this the coordinator keeps writing to the original
        // (front) binding regardless of which tab is shown.
        context.coordinator.updateBinding($text)

        // Apply font size / family change. familyName mismatch handles the
        // case where the user switched faces; size mismatch handles +/- steps.
        let desired = resolveFont()
        let current = uiView.font
        if current?.pointSize != desired.pointSize || current?.familyName != desired.familyName {
            uiView.font = desired
        }

        if uiView.text != text, !context.coordinator.isHandlingProgrammaticChange {
            let selectedRange = uiView.selectedRange
            uiView.text = text
            let maxLocation = min(selectedRange.location, uiView.text.utf16.count)
            uiView.selectedRange = NSRange(location: maxLocation, length: 0)
            context.coordinator.lastValue = text
        }

        context.coordinator.attach(textView: uiView)
        context.coordinator.configureAccessoryView(
            fieldNames: fieldNames,
            snippets: snippets
        )
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        @Binding var text: String

        weak var textView: UITextView?
        var lastValue: String = ""
        var isHandlingProgrammaticChange = false

        private var lastFieldNames: [String] = []
        private var lastSnippets: [String] = []

        init(text: Binding<String>) {
            self._text = text
        }

        func attach(textView: UITextView) {
            self.textView = textView
        }

        /// Called by `updateUIView` on every SwiftUI render to keep the binding
        /// pointing to the currently active tab (front / back / css).
        func updateBinding(_ binding: Binding<String>) {
            _text = binding
        }

        func textViewDidChange(_ textView: UITextView) {
            lastValue = textView.text
            text = textView.text
        }

        func configureAccessoryView(fieldNames: [String], snippets: [String]) {
            guard fieldNames != lastFieldNames || snippets != lastSnippets else { return }
            lastFieldNames = fieldNames
            lastSnippets = snippets
            textView?.inputAccessoryView = makeAccessoryView(fieldNames: fieldNames, snippets: snippets)
            textView?.reloadInputViews()
        }
    }
}

private extension TemplateSourceEditor {
    /// Resolves the user's stored font family into a UIFont, falling back to
    /// the monospaced system font when the named face fails to load (e.g.
    /// "Monospace" is a logical name, not an installed face).
    func resolveFont() -> UIFont {
        if let named = UIFont(name: fontFamilyRaw, size: CGFloat(fontSize)) {
            return named
        }
        return .monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .regular)
    }
}

private extension TemplateSourceEditor.Coordinator {
    func makeAccessoryView(fieldNames: [String], snippets: [String]) -> UIView {
        // Outer container
        let container = UIView()
        container.backgroundColor = UIColor.secondarySystemBackground
        container.frame = CGRect(x: 0, y: 0, width: 0, height: 50)

        let topLine = UIView()
        topLine.backgroundColor = UIColor.separator
        topLine.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(topLine)

        // Scrollable left area
        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        container.addSubview(scrollView)

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 2
        scrollView.addSubview(stack)

        stack.addArrangedSubview(makeIconButton(systemName: "arrow.uturn.backward", title: L("Undo")) { [weak self] in
            self?.textView?.undoManager?.undo()
        })
        stack.addArrangedSubview(makeIconButton(systemName: "arrow.uturn.forward", title: L("Redo")) { [weak self] in
            self?.textView?.undoManager?.redo()
        })
        stack.addArrangedSubview(makeIconButton(systemName: "magnifyingglass", title: L("Find")) { [weak self] in
            self?.textView?.findInteraction?.presentFindNavigator(showingReplace: false)
        })

        if !fieldNames.isEmpty {
            stack.addArrangedSubview(makeSeparatorView())
            let fieldActions = fieldNames.map { name in
                UIAction(title: name) { [weak self] _ in self?.insert("{{\(name)}}") }
            }
            stack.addArrangedSubview(makeMenuButton(
                title: L("Insert field"),
                menu: UIMenu(children: fieldActions)
            ))
        }

        if !snippets.isEmpty {
            stack.addArrangedSubview(makeSeparatorView())
            let tokenActions = snippets.map { token in
                UIAction(title: token) { [weak self] _ in self?.insert(token) }
            }
            stack.addArrangedSubview(makeMenuButton(
                title: L("Insert"),
                menu: UIMenu(children: tokenActions)
            ))
        }

        // Done button pinned to right, outside scroll area
        let doneButton = makeDoneButton(title: L("Done")) { [weak self] in
            self?.textView?.resignFirstResponder()
        }
        doneButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(doneButton)

        NSLayoutConstraint.activate([
            topLine.topAnchor.constraint(equalTo: container.topAnchor),
            topLine.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            topLine.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            topLine.heightAnchor.constraint(equalToConstant: 0.5),

            doneButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            doneButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 4),
            scrollView.trailingAnchor.constraint(equalTo: doneButton.leadingAnchor, constant: -4),
            scrollView.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])

        return container
    }

    func insert(_ string: String) {
        guard let textView, let range = textView.selectedTextRange else { return }
        isHandlingProgrammaticChange = true
        textView.replace(range, withText: string)
        isHandlingProgrammaticChange = false
        textViewDidChange(textView)
    }

    func makeIconButton(systemName: String, title: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.accessibilityLabel = title
        var cfg = UIButton.Configuration.plain()
        cfg.image = UIImage(systemName: systemName)
        cfg.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8)
        button.configuration = cfg
        button.tintColor = UIColor.label
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        requireTouchSize(button)
        return button
    }

    func makeMenuButton(title: String, menu: UIMenu) -> UIButton {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        var cfg = UIButton.Configuration.plain()
        cfg.attributedTitle = AttributedString(
            title,
            attributes: AttributeContainer([.font: UIFont.preferredFont(forTextStyle: .callout)])
        )
        cfg.image = UIImage(systemName: "chevron.down")
        cfg.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption2)
        cfg.imagePlacement = .trailing
        cfg.imagePadding = 3
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 6)
        button.configuration = cfg
        button.tintColor = UIColor.label
        button.menu = menu
        button.showsMenuAsPrimaryAction = true
        requireTouchSize(button)
        return button
    }

    func makeDoneButton(title: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        var cfg = UIButton.Configuration.plain()
        cfg.attributedTitle = AttributedString(
            title,
            attributes: AttributeContainer([.font: UIFont.preferredFont(forTextStyle: .headline)])
        )
        cfg.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 4)
        button.configuration = cfg
        button.tintColor = UIColor.tintColor
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        requireTouchSize(button)
        return button
    }

    func requireTouchSize(_ button: UIButton) {
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }

    func makeSeparatorView() -> UIView {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = UIColor.separator
        view.widthAnchor.constraint(equalToConstant: 0.5).isActive = true
        view.heightAnchor.constraint(equalToConstant: 20).isActive = true
        return view
    }
}

#else

struct TemplateSourceEditor: View {
    @Binding var text: String

    let fieldNames: [String]
    let snippets: [String]
    var fontSize: Double = 14.0
    var fontFamilyRaw: String = "Menlo"

    var body: some View {
        TextEditor(text: $text)
            .font(.system(size: fontSize, design: .monospaced))
            .scrollContentBackground(.hidden)
    }
}

#endif
