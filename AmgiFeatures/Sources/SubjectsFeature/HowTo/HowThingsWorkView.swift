//
//  HowThingsWorkView.swift
//  SubjectsFeature
//

package import SwiftUI
import Theme
import UI

/// What the app can do, as short pictures. Each opens with three steps.
package struct HowThingsWorkView: View {
    package init() {}

    @Environment(\.palette) private var palette

    package var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                Text("Short pictures. Tap one to see how it goes.", bundle: .module)
                    .foregroundStyle(palette.textSecondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: AmgiSpacing.lg)], spacing: AmgiSpacing.lg) {
                    ForEach(HowTo.allCases) { topic in
                        NavigationLink { HowToPage(topic: topic) } label: { tile(topic) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("howto.\(topic.rawValue)")
                    }
                }
            }
            .padding(AmgiSpacing.lg)
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
        }
        .background(palette.background)
        .navigationTitle(L("How Things Work"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tile(_ topic: HowTo) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            HowPicture(topic: topic)
                .aspectRatio(2.1, contentMode: .fit)
                .padding(AmgiSpacing.sm)
                .background(palette.background, in: .rect(cornerRadius: AmgiRadius.small))
            HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.sm) {
                Image(systemName: topic.symbol)
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(topic.title)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                    Text(topic.subtitle)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
        }
        .padding(AmgiSpacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.surface, in: .rect(cornerRadius: AmgiRadius.inset))
        .contentShape(.rect)
    }
}

/// The moving picture, and how to do it.
private struct HowToPage: View {
    let topic: HowTo

    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AmgiSpacing.xl) {
                HowPicture(topic: topic, isMoving: true)
                    .aspectRatio(2.1, contentMode: .fit)
                    .padding(AmgiSpacing.md)
                    .background(palette.surface, in: .rect(cornerRadius: AmgiRadius.inset))
                VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                    ForEach(Array(topic.steps.enumerated()), id: \.offset) { number, step in
                        HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.md) {
                            Text(number + 1, format: .number)
                                .amgiFont(.bodyEmphasis)
                                .foregroundStyle(palette.accent)
                                .frame(minWidth: 24)
                            Text(step)
                                .foregroundStyle(palette.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(AmgiSpacing.lg)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(palette.background)
        .navigationTitle(topic.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The same pages above another one.
struct HowThingsWorkSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            HowThingsWorkView()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
        }
        .presentationSizing(.page)
    }
}
