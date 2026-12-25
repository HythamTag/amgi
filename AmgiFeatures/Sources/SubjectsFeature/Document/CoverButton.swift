//
//  CoverButton.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// Hides a part of a slide in a test. A tap lifts it, another one puts it back.
final class CoverButton: UIButton {
    private(set) var cover: Cover?
    private let model: DocumentModel

    init(model: DocumentModel) {
        self.model = model
        super.init(frame: .zero)
        layer.cornerRadius = 6
        layer.borderWidth = 2
        accessibilityIdentifier = "subjects.cover"
        addAction(UIAction { [weak self] _ in
            guard let self, let cover else { return }
            self.model.toggle(cover)
        }, for: .touchUpInside)
        // A long press, so that a test never deletes anything by accident.
        menu = UIMenu(children: [
            UIAction(
                title: L("Remove Cover"), image: UIImage(systemName: "trash"), attributes: .destructive
            ) { [weak self] _ in
                guard let self, let cover else { return }
                self.model.delete(cover)
            },
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ cover: Cover, isLifted: Bool, isTest: Bool, accent: UIColor) {
        self.cover = cover
        let hides = isTest && !isLifted
        isUserInteractionEnabled = isTest
        backgroundColor = hides ? accent : .clear
        layer.borderColor = accent.withAlphaComponent(hides ? 1 : 0.45).cgColor
        setImage(hides ? UIImage(systemName: "eye") : nil, for: .normal)
        tintColor = .white
        accessibilityElementsHidden = !isTest
        accessibilityLabel = isLifted ? L("Shown, tap to hide") : L("Hidden, tap to show")
    }
}
