//
//  NoteVersionsView.swift
//  BrowseFeature
//

import SwiftUI
import Theme
import UI

/// The card before its changes, beside the card now.
struct NoteVersionsView: View {
    let model: NoteEditorModel
    let onGoBack: () -> Void

    @Environment(\.palette) private var palette
    @State private var chosen: Date?
    @State private var isWide = false

    var body: some View {
        if model.versions.isEmpty {
            ContentUnavailableView(
                L("No Old Versions"),
                systemImage: "clock.arrow.circlepath",
                description: Text("When you change this card, the version before stays here.", bundle: .module)
            )
            .background(palette.background)
        } else {
            let version = model.versions.first { $0.date == chosen } ?? model.versions[model.versions.count - 1]
            VStack(spacing: 0) {
                HStack {
                    Picker(L("Version"), selection: Binding(get: { version.date }, set: { chosen = $0 })) {
                        ForEach(model.versions.reversed()) { version in
                            Text(version.date, format: .dateTime.day().month().hour().minute()).tag(version.date)
                        }
                    }
                    .pickerStyle(.menu)
                    Spacer()
                    Button(L("Go Back to This"), systemImage: "arrow.uturn.backward") {
                        model.goBack(to: version)
                        onGoBack()
                    }
                    .buttonStyle(.bordered)
                    .disabled(version.fields == model.fieldValues)
                    .accessibilityIdentifier("editor.goBack")
                }
                .padding(AmgiSpacing.md)
                Divider()
                let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    face(L("Before"), version.fields)
                    Divider()
                    face(L("Now"), model.fieldValues)
                }
            }
            .background(palette.background)
            .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { isWide = $0 }
        }
    }

    private func face(_ title: String, _ fields: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
                .padding([.horizontal, .top], AmgiSpacing.lg)
            if let notetype = model.notetype {
                UnsavedCardFace(notetype: notetype, fields: fields)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
