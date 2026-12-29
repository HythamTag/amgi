//
//  OlderWritingView.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// How a document was written on before. A slider goes back through the last
/// month, and one button brings a version back.
struct OlderWritingView: View {
    @Bindable var older: OlderWriting
    let onGoBack: (WritingHistory.Version) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            Group {
                if older.versions.isEmpty {
                    ContentUnavailableView(
                        L("Nothing Older Yet"), systemImage: "clock.arrow.circlepath",
                        description: Text("When you write, Amgi keeps how it was before. For \(WritingHistory.days) days you can go back.", bundle: .module)
                    )
                } else {
                    SlidePages(model: older.preview)
                        .ignoresSafeArea(edges: .bottom)
                        .overlay(alignment: .bottom) { bar }
                }
            }
            .background(palette.background)
            .navigationTitle(older.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close"), systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("older.close")
                }
            }
        }
        .task(id: older.place) {
            // Not every step of a quick move.
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { older.show() }
        }
        .onDisappear { older.close() }
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            HStack(spacing: AmgiSpacing.md) {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(older.version.map { OlderWriting.text($0.date) } ?? L("As It Is Now"))
                        .amgiFont(.cardTitle)
                        .foregroundStyle(palette.textPrimary)
                    Text(older.version == nil ? L("Go left to see how it was before") : older.change)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("older.change")
                }
                Spacer(minLength: 0)
                Button(L("Go Back to This"), systemImage: "arrow.uturn.backward") {
                    guard let version = older.version else { return }
                    dismiss()
                    onGoBack(version)
                }
                .buttonStyle(AmgiPrimaryButtonStyle())
                .disabled(older.version == nil)
                .accessibilityIdentifier("older.goBack")
            }
            HStack(spacing: AmgiSpacing.sm) {
                step(-1, L("One Step Older"), "chevron.backward")
                Slider(
                    value: Binding(get: { Double(older.place) }, set: { older.place = Int($0.rounded()) }),
                    in: 0...Double(older.versions.count), step: 1
                )
                .accessibilityLabel(L("Older versions"))
                .accessibilityValue(older.version.map { OlderWriting.text($0.date) } ?? L("As It Is Now"))
                .accessibilityIdentifier("older.slider")
                step(1, L("One Step Newer"), "chevron.forward")
            }
            HStack {
                if let first = older.versions.first { Text(first.date, format: .dateTime.day().month(.wide)) }
                Spacer()
                Text("now", bundle: .module)
            }
            .amgiFont(.micro)
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, 52)
        }
        .padding(AmgiSpacing.lg)
        .frame(maxWidth: 660)
        .amgiMaterial(.regular, in: .rect(cornerRadius: AmgiRadius.card))
        .padding(AmgiSpacing.lg)
    }

    private func step(_ step: Int, _ title: String, _ symbol: String) -> some View {
        Button(title, systemImage: symbol) { older.place += step }
            .labelStyle(.iconOnly)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
            .disabled(!(0...older.versions.count).contains(older.place + step))
            .accessibilityIdentifier(step < 0 ? "older.before" : "older.after")
    }
}
