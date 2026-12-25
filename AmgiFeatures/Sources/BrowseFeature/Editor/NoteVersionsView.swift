//
//  NoteVersionsView.swift
//  BrowseFeature
//

import SwiftUI
import Theme
import UI

/// The card before its changes, beside the card now, with the differences
/// marked.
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
            let marked = Self.marked(old: version.fields, new: model.fieldValues)
            VStack(spacing: 0) {
                chips(version)
                Divider()
                let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    face(title(of: version), marked.old) {
                        Button(L("Go Back to This"), systemImage: "arrow.uturn.backward") {
                            model.goBack(to: version)
                            onGoBack()
                        }
                        .buttonStyle(.bordered)
                        .disabled(version.fields == model.fieldValues)
                        .accessibilityIdentifier("editor.goBack")
                    }
                    Divider()
                    face(L("Now"), marked.new) { EmptyView() }
                }
                Divider()
                Text("Red was taken out, green is new.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AmgiSpacing.md)
            }
            .background(palette.background)
            .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { isWide = $0 }
        }
    }

    /// Newest first.
    private func chips(_ chosen: NoteVersion) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: AmgiSpacing.sm) {
                ForEach(model.versions.reversed()) { version in
                    Chip(title: title(of: version), isOn: version == chosen) { self.chosen = version.date }
                }
            }
            .padding(AmgiSpacing.md)
        }
        .scrollIndicators(.hidden)
    }

    private func title(of version: NoteVersion) -> String {
        let isToday = Calendar.current.isDateInToday(version.date)
        let date = version.date.formatted(isToday ? .dateTime.hour().minute() : .dateTime.day().month().hour().minute())
        let day = isToday ? L("Today \(date)") : date
        return version == model.versions.first && model.versions.count > 1 ? L("First version, \(day)") : day
    }

    static func marked(old: [String], new: [String]) -> (old: [String], new: [String]) {
        guard old.count == new.count else { return (old, new) }
        let pairs = zip(old, new).map { TextChange.marked(old: $0, new: $1) }
        return (pairs.map(\.old), pairs.map(\.new))
    }

    private var markStyle: String {
        """
        mark.\(TextChange.removedClass), mark.\(TextChange.addedClass) { color: inherit; border-radius: 4px; }
        mark.\(TextChange.removedClass) { background: color-mix(in srgb, \(palette.danger.css) 26%, transparent); }
        mark.\(TextChange.addedClass) { background: color-mix(in srgb, \(palette.positive.css) 26%, transparent); }
        """
    }

    private func face(_ title: String, _ fields: [String], @ViewBuilder button: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).amgiFont(.captionBold).foregroundStyle(palette.textSecondary)
                Spacer()
                button()
            }
            .frame(minHeight: 44)
            .padding([.horizontal, .top], AmgiSpacing.md)
            if let notetype = model.notetype {
                UnsavedCardFace(notetype: notetype, fields: fields, extraStyle: markStyle)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
