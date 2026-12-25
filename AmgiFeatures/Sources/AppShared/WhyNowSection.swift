//
//  WhyNowSection.swift
//  AppShared
//

import AnkiKit
import Charts
import SwiftUI
import Theme
import UI

/// Why the card comes now, with the curve of its memory.
struct WhyNowSection: View {
    let info: CardInfo
    /// About when a new card comes, counted from today.
    let firstDay: Int?

    @Environment(\.palette) private var palette

    var body: some View {
        let curve = MemoryCurve(info), reason = WhyNow(info)
        if reason != nil || !curve.lines.isEmpty {
            Section(L("Why Now?")) {
                VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                    if let reason {
                        Text(text(of: reason)).amgiFont(.body).foregroundStyle(palette.textPrimary)
                    }
                    if !curve.lines.isEmpty { chart(curve) }
                }
                .padding(.vertical, AmgiSpacing.xs)
            }
            .accessibilityIdentifier("card.whyNow")
        }
    }

    private func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }

    private func text(of reason: WhyNow) -> String {
        switch reason {
        case .new:
            firstTime
        case .learning:
            L("You are still learning this card. It comes back after a few minutes, until you know it well enough for a whole day.")
        case .right(let chance, let goal):
            L("The chance that you still know it is \(percent(chance)). Your goal is \(percent(goal)), so today is the right day.")
        case .late(let chance, let goal):
            L("The chance that you still know it is only \(percent(chance)). Your goal is \(percent(goal)), so it is a little late, but still worth it.")
        case .early(let chance, let goal):
            L("The chance that you still know it is \(percent(chance)). Your goal is \(percent(goal)), so it would also be fine later.")
        }
    }

    private var firstTime: String {
        guard let firstDay else { return L("This card is new. You see it for the first time.") }
        guard firstDay > 0, let date = Calendar.current.date(byAdding: .day, value: firstDay, to: .now) else {
            return L("This card is new. It comes today.")
        }
        return L("This card is new. It comes for the first time around \(date.formatted(.dateTime.weekday(.wide).day().month(.wide))). After that, your answers decide the day.")
    }

    private func chart(_ curve: MemoryCurve) -> some View {
        let lowest = curve.lines.joined().map(\.chance).min() ?? 0
        return Chart {
            ForEach(Array(curve.lines.enumerated()), id: \.offset) { number, line in
                ForEach(Array(line.enumerated()), id: \.offset) { _, point in
                    LineMark(
                        x: .value(L("Date"), point.date), y: .value(L("Chance"), point.chance),
                        series: .value(L("Answer"), number)
                    )
                    .foregroundStyle(palette.accent)
                }
            }
            if let goal = info.goal {
                RuleMark(y: .value(L("Goal"), goal))
                    .foregroundStyle(palette.positive)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
        .chartYScale(domain: max(0, min(lowest, info.goal ?? 1) - 0.1)...1)
        .chartYAxis { AxisMarks(format: FloatingPointFormatStyle<Double>.Percent.percent.precision(.fractionLength(0)), values: .automatic(desiredCount: 3)) }
        .frame(height: 150)
        .accessibilityLabel(L("How your memory of this card faded after each answer"))
    }
}
