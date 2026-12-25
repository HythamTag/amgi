//
//  CardCodeView.swift
//  BrowseFeature
//

import AnkiKit
import AnkiServices
import AppShared
import Dependencies
import SwiftUI
import Theme
import UI

/// The code of one field, and beside it the card it makes.
struct CardCodeView: View {
    @Bindable var model: NoteEditorModel

    @Environment(\.palette) private var palette
    @State private var field = 0
    @State private var isWide = false

    var body: some View {
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            VStack(alignment: .leading, spacing: 0) {
                Picker(L("Field"), selection: $field) {
                    ForEach(Array(model.fieldNames.enumerated()), id: \.offset) { index, name in
                        Text(CardEditorPage.title(of: name)).tag(index)
                    }
                }
                .pickerStyle(.menu)
                .padding(.horizontal, AmgiSpacing.md)
                SourceEditor(text: $model[fieldAt: field])
                    .padding(.horizontal, AmgiSpacing.lg)
                    .accessibilityIdentifier("editor.code")
            }
            .background(palette.surface)
            Divider()
            if let notetype = model.notetype {
                UnsavedCardFace(notetype: notetype, fields: model.fieldValues)
            }
        }
        .background(palette.background)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { isWide = $0 }
    }
}

/// The card that these fields would make.
struct UnsavedCardFace: View {
    let notetype: Notetype
    let fields: [String]
    /// Is added to the style of the card.
    var extraStyle = ""

    @Dependency(\.cardRenderingService) private var rendering
    @State private var card: RenderedCard?

    var body: some View {
        CardFace(card: card, css: notetype.config.css + "\n" + extraStyle)
            .task(id: fields) {
                // Waits for a short stop in typing.
                if card != nil { try? await Task.sleep(for: .milliseconds(300)) }
                guard !Task.isCancelled else { return }
                let service = rendering
                let drawn = try? await Task.detached { [notetype, fields] in
                    try service.renderUncommittedCard(notetype, 0, fields)
                }.value
                if let drawn, !Task.isCancelled { card = drawn }
            }
    }
}
