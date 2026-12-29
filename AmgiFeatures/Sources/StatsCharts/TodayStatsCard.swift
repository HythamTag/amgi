//
//  TodayStatsCard.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import SwiftUI
import Theme
import UI
public import AnkiKit

/// What was answered in the last days, today included.
struct PeriodCounts: Equatable {
    private(set) var new = 0
    private(set) var learningAgain = 0
    private(set) var almostKnown = 0
    private(set) var known = 0
    /// Without changing when the cards come back.
    private(set) var practised = 0
    private(set) var milliseconds = 0
    private(set) var daysStudied = 0

    var answers: Int { new + learningAgain + almostKnown + known + practised }

    init(_ reviews: ReviewCountsAndTimes, days: Int) {
        let period = (1 - max(days, 1))...0
        for (day, count) in reviews.count where period.contains(day) {
            let before = answers
            new += count.learn
            learningAgain += count.relearn
            almostKnown += count.young
            known += count.mature
            practised += count.filtered
            if answers > before { daysStudied += 1 }
        }
        for (day, time) in reviews.time where period.contains(day) {
            milliseconds += time.learn + time.relearn + time.young + time.mature + time.filtered
        }
    }
}

public struct PeriodStatsCard: View {
    let period: StatsPeriod
    let today: TodayCounts
    let reviews: ReviewCountsAndTimes

    public init(period: StatsPeriod, today: TodayCounts, reviews: ReviewCountsAndTimes) {
        self.period = period
        self.today = today
        self.reviews = reviews
    }

    @Environment(\.palette) private var palette

    private var periodTitle: String {
        switch period {
        case .day: return L("Today")
        case .week: return L("Last 7 Days")
        case .month: return L("Last 30 Days")
        case .threeMonths: return L("Last 3 Months")
        case .year: return L("Last Year")
        case .all: return L("All Time")
        }
    }

    private var todayAccuracy: String {
        guard today.answerCount > 0 else { return "---" }
        let pct = Int(Double(today.correctCount) / Double(today.answerCount) * 100)
        return "\(pct)%"
    }

    private var todayMatureAccuracy: String {
        guard today.matureCount > 0 else { return "---" }
        let pct = Int(Double(today.matureCorrect) / Double(today.matureCount) * 100)
        return "\(pct)%"
    }

    public var body: some View {
        AmgiCard(
            background: .surface,
            cornerRadius: AmgiRadius.inset,
            contentInsets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        ) {
            statsContent
        }
    }

    @ViewBuilder
    private var statsContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(periodTitle)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)

            if period == .day {
                HStack(spacing: AmgiSpacing.sm) {
                    statItem(title: L("Answers"), value: "\(today.answerCount)", color: palette.textPrimary)
                    statItem(title: L("Time"), value: formatMillis(UInt64(today.answerMillis)), color: palette.textPrimary)
                    statItem(title: L("Right"), value: todayAccuracy, color: palette.positive)
                    statItem(title: L("Right, Known Ones"), value: todayMatureAccuracy, color: palette.cardStateMature)
                }
                Divider()
                HStack(spacing: AmgiSpacing.sm) {
                    statBadge(L("New"), count: today.learnCount, color: palette.cardStateNew)
                    statBadge(L("Learning Again"), count: today.relearnCount, color: palette.cardStateRelearn)
                    statBadge(L("Repeated"), count: today.reviewCount, color: palette.cardStateLearning)
                    statBadge(L("Wrong"), count: today.answerCount - today.correctCount, color: palette.danger)
                }
            } else {
                let sum = PeriodCounts(reviews, days: period.days)
                HStack(spacing: AmgiSpacing.sm) {
                    statItem(title: L("Answers"), value: "\(sum.answers)", color: palette.textPrimary)
                    statItem(title: L("Time"), value: formatMillis(UInt64(sum.milliseconds)), color: palette.textPrimary)
                    statItem(title: L("Days Studied"), value: "\(sum.daysStudied)", color: palette.textPrimary)
                }
                Divider()
                HStack(spacing: AmgiSpacing.sm) {
                    statBadge(L("New"), count: sum.new, color: palette.cardStateNew)
                    statBadge(L("Learning Again"), count: sum.learningAgain, color: palette.cardStateRelearn)
                    statBadge(L("Almost Known"), count: sum.almostKnown, color: palette.cardStateLearning)
                    statBadge(L("Known"), count: sum.known, color: palette.cardStateMature)
                    if sum.practised > 0 { statBadge(L("Only Practised"), count: sum.practised, color: palette.textPrimary) }
                }
            }
        }
    }
}

private extension PeriodStatsCard {
    func statItem(title: String, value: String, color: Color) -> some View {
        VStack(spacing: AmgiSpacing.xxs) {
            Text(value).amgiFont(.sectionHeading).foregroundStyle(color)
            Text(title).amgiFont(.caption).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }

    func statBadge(_ title: String, count: Int, color: Color) -> some View {
        VStack(spacing: AmgiSpacing.xxs) {
            Text("\(count)").amgiFont(.bodyEmphasis).foregroundStyle(color)
            Text(title).amgiFont(.micro).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(count)")
    }

    func formatMillis(_ ms: UInt64) -> String {
        let seconds = ms / 1000
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        return "\(minutes / 60)h \(minutes % 60)m"
    }
}

// MARK: - Preview

#if DEBUG
#Preview("Today") {
    PeriodStatsCard(period: .day, today: .sample, reviews: .sampleYear)
        .padding()
}

#Preview("Last Month") {
    PeriodStatsCard(period: .month, today: .sample, reviews: .sampleYear)
        .padding()
}
#endif
