//
//  HomeHead.swift
//  SubjectsFeature
//

import AppCore
import Foundation
import SwiftUI
import Theme

/// The day, and a friendly word.
struct HomeHead: View {
    let now: Date

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            // At one at night it is still the day of the cards and the plan.
            Text(StudyDay.today(now).date(), format: .dateTime.weekday(.wide).day().month(.wide))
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
