//
//  ChartHead.swift
//  StatsCharts
//

import SwiftUI
import Theme

/// What a chart is about, for somebody who sees one for the first time.
struct ChartHead: View {
    let title: String
    let about: String
    var value: String?

    @Environment(\.palette) private var palette

    #if os(watchOS)
    private static let font = AmgiFont.bodyEmphasis
    #else
    private static let font = AmgiFont.serifHeading
    #endif

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.md) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(title)
                    .amgiFont(Self.font)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(about)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let value {
                Text(value).amgiFont(.captionBold).foregroundStyle(palette.textSecondary)
            }
        }
        .padding(.bottom, AmgiSpacing.xs)
    }
}
