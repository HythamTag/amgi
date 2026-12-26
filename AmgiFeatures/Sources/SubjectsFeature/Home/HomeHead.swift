//
//  HomeHead.swift
//  SubjectsFeature
//

import Foundation
import SwiftUI
import Theme

/// The day, and a friendly word.
struct HomeHead: View {
    let now: Date

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            Text(now, format: .dateTime.weekday(.wide).day().month(.wide))
                .textCase(.uppercase)
                .amgiFont(.overline)
                .foregroundStyle(palette.textTertiary)
            Text(Self.greeting(at: now))
                .amgiFont(.serifHero)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.head")
    }

    static func greeting(at time: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: time) {
        case 4..<12: L("Good morning")
        case 12..<17: L("Good afternoon")
        default: L("Good evening")
        }
    }
}

/// The name of a part of Home, and what else can be done there.
struct HomeTitle<More: View>: View {
    let title: String
    @ViewBuilder let more: More

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .amgiFont(.serifHeading)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: AmgiSpacing.sm)
            more
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.accent)
        }
        .frame(minHeight: 44)
    }
}

extension HomeTitle where More == EmptyView {
    init(title: String) { self.init(title: title) { EmptyView() } }
}
