//
//  MapTestViews.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// While someone tests themselves on a map.
struct MapTestBar: View {
    let map: MapModel
    let onDraw: () -> Void
    /// `nil` without cards.
    let onTomorrow: (([Int64]) -> Void)?

    @Environment(\.palette) private var palette

    var body: some View {
        if let test = map.test {
            Group {
                if test.asked.isEmpty {
                    onlyNames
                } else if test.isOver {
                    MapTestResult(map: map, test: test, onTomorrow: onTomorrow)
                } else if let open = map.map[test.open] {
                    question(open)
                } else {
                    progress(test)
                }
            }
            .amgiMaterial(.regular, in: .rect(cornerRadius: AmgiRadius.card))
            .animation(AmgiMotion.quick, value: test.open)
        }
    }

    private func progress(_ test: MapTest) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AmgiSpacing.lg) { steps(test) }
            VStack(spacing: AmgiSpacing.md) { steps(test) }.padding(.vertical, AmgiSpacing.lg)
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .frame(minHeight: 60)
    }

    @ViewBuilder
    private func steps(_ test: MapTest) -> some View {
        Text("\(test.opened) of \(test.asked.count) opened", bundle: .module)
            .amgiFont(.body, .monospacedDigits)
            .foregroundStyle(palette.textPrimary)
        Button(test.showsHints ? L("Hide First Words") : L("Show First Words")) { map.changeTest { $0.showsHints.toggle() } }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("map.test.hints")
        // Later some of the answers were seen already.
        if test.opened == 0, canBeDrawn { draw }
        Button(L("End")) { map.changeTest { $0.isOver = true } }
            .buttonStyle(.amgiProminent)
            .accessibilityIdentifier("map.test.end")
    }

    /// With only one box there is nothing to remember.
    private var canBeDrawn: Bool { MapComparison.asked(on: map.map).count > 1 }

    private var draw: some View {
        Button(L("Draw It From Memory"), action: onDraw)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("map.test.draw")
    }

    @ViewBuilder
    private var onlyNames: some View {
        VStack(spacing: AmgiSpacing.md) {
            Text("There is nothing in the boxes yet. A test covers what is in them.", bundle: .module)
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
            if canBeDrawn { draw }
        }
        .padding(AmgiSpacing.lg)
    }

    private func question(_ box: MapBox) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(box.shownName)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Text("Did you know it?", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            Button(L("Not Yet")) { map.changeTest { $0.answer(false) } }
                .buttonStyle(.bordered)
                .tint(palette.danger)
                .accessibilityIdentifier("map.test.no")
            Button(L("I Knew It")) { map.changeTest { $0.answer(true) } }
                .buttonStyle(.bordered)
                .tint(palette.positive)
                .accessibilityIdentifier("map.test.yes")
        }
        .controlSize(.large)
        .padding(AmgiSpacing.md)
        .padding(.leading, AmgiSpacing.xs)
    }
}

private struct MapTestResult: View {
    let map: MapModel
    let test: MapTest
    let onTomorrow: (([Int64]) -> Void)?

    /// Once is enough.
    @State private var hasAsked = false
    @Environment(\.palette) private var palette

    var body: some View {
        let missed = test.missed(on: map.map), cards = map.cards(in: Set(missed.map(\.id)))
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            Text("\(test.known) of \(test.asked.count) known", bundle: .module)
                .amgiFont(.sectionHeading)
                .foregroundStyle(palette.textPrimary)
            ProgressView(value: Double(test.known), total: Double(test.asked.count))
                .tint(palette.positive)
                .accessibilityHidden(true)
            if missed.isEmpty {
                Text("You knew all of it.", bundle: .module)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textSecondary)
            } else {
                Text("Not yet", bundle: .module)
                    .amgiFont(.captionBold)
                    .foregroundStyle(palette.textSecondary)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(missed) { box in row(box) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: min(CGFloat(missed.count) * 44, 220))
                Button { map.setTest(MapTest(of: map.map, only: Set(missed.map(\.id)))) } label: {
                    Text(missed.count == 1 ? L("Test This One Again") : L("Test These \(missed.count) Again")).frame(maxWidth: .infinity)
                }
                .buttonStyle(AmgiPrimaryButtonStyle())
                .accessibilityIdentifier("map.test.again")
                if let onTomorrow, !cards.isEmpty {
                    Button {
                        hasAsked = true
                        onTomorrow(cards)
                    } label: {
                        Label(L("Ask Me Their Cards Tomorrow"), systemImage: "calendar").frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.bordered)
                    .disabled(hasAsked)
                    .accessibilityIdentifier("map.test.tomorrow")
                }
            }
            Button { map.setTest(MapTest(of: map.map)) } label: {
                Text("Test All Again", bundle: .module).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(AmgiSpacing.xl)
        .frame(width: 340)
    }

    private func row(_ box: MapBox) -> some View {
        Button { map.show([box.id]) } label: {
            HStack {
                Text(box.shownName)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: AmgiSpacing.md)
                if let slide = box.slide {
                    Text("page \(slide.pageName)", bundle: .module).foregroundStyle(palette.textSecondary)
                }
            }
            .amgiFont(.body)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
