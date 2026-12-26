//
//  StatsChartStack.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 20.08.2026.
//

public import SwiftUI
public import AnkiKit
import Theme

public struct StatsChartStack: View {
    private let graphs: GraphsSnapshot
    private let period: StatsPeriod
    private let isCompact: Bool
    private let isWide: Bool

    /// - Parameter isWide: puts the charts in two columns.
    public init(graphs: GraphsSnapshot, period: StatsPeriod, isCompact: Bool = false, isWide: Bool = false) {
        self.graphs = graphs
        self.period = period
        self.isCompact = isCompact
        self.isWide = isWide
    }

    /// Only the older way of timing cards has it.
    private var hasEase: Bool { !graphs.fsrs && !graphs.eases.eases.isEmpty }

    public var body: some View {
        if isWide {
            PeriodStatsCard(period: period, today: graphs.today, reviews: graphs.reviews)
            HeatmapChartOptimized(reviews: graphs.reviews)
            HStack(alignment: .top, spacing: AmgiSpacing.lg) {
                LazyVStack(spacing: AmgiSpacing.lg) {
                    FutureDueChart(futureDue: graphs.futureDue, period: period)
                    CardCountsChart(cardCounts: graphs.cardCounts)
                    if hasEase { EaseChart(eases: graphs.eases) }
                    ButtonsChart(buttons: graphs.buttons, period: period)
                    RetentionChart(trueRetention: graphs.trueRetention)
                }
                LazyVStack(spacing: AmgiSpacing.lg) {
                    ReviewsChart(reviews: graphs.reviews, period: period)
                    IntervalsChart(intervals: graphs.intervals)
                    HourlyChart(hours: graphs.hours, period: period)
                    AddedChart(added: graphs.added, period: period)
                    RetrievabilityChart(retrievability: graphs.retrievability)
                }
            }
        } else {
            singleColumn
        }
    }

    @ViewBuilder
    private var singleColumn: some View {
        PeriodStatsCard(period: period, today: graphs.today, reviews: graphs.reviews)
        FutureDueChart(futureDue: graphs.futureDue, period: period)
        if !isCompact {
            HeatmapChartOptimized(reviews: graphs.reviews)
        }
        ReviewsChart(reviews: graphs.reviews, period: period)
        CardCountsChart(cardCounts: graphs.cardCounts)
        IntervalsChart(intervals: graphs.intervals)
        if hasEase { EaseChart(eases: graphs.eases) }
        HourlyChart(hours: graphs.hours, period: period)
        ButtonsChart(buttons: graphs.buttons, period: period)
        AddedChart(added: graphs.added, period: period)
        RetentionChart(trueRetention: graphs.trueRetention)
        RetrievabilityChart(retrievability: graphs.retrievability)
    }
}
