//
//  StatsDashboardContent.swift
//  StatsFeature
//
//  Created by Vladimir Gusev on 10.08.2026.
//

import SwiftUI
import Theme
import UI
import StatsCharts
import AnkiKit

struct StatsDashboardContent: View {

    enum State {
        case loading
        case loaded(GraphsSnapshot)
        case failed(String)
    }

    let state: State
    @Binding var period: StatsPeriod
    let onRetry: () -> Void
    let streak: StreakSummary?
    let isRefreshing: Bool

    @SwiftUI.State private var isWide = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: AmgiSpacing.lg) {
                Picker(L("Time period"), selection: $period) {
                    ForEach(StatsPeriod.allCases, id: \.self) { period in
                        Text(period.shortLabel)
                            .accessibilityLabel(period.title)
                            .tag(period)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 560)

                if let streak {
                    StreakCard(streak: streak.days, comparison: streak.comparison)
                }

                switch state {
                case .loading:
                    ProgressView(L("Loading statistics...")).padding(.top, 40)
                case .failed(let message):
                    ContentUnavailableView {
                        Label(L("Couldn't Load Stats"), systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(message)
                    } actions: {
                        Button(L("Try Again")) { onRetry() }
                    }
                case .loaded(let graphs):
                    StatsChartStack(graphs: graphs, period: period, isWide: isWide)
                        .opacity(isRefreshing ? 0.4 : 1)
                        .overlay(alignment: .top) {
                            if isRefreshing { ProgressView().padding(.top, 40) }
                        }
                        .animation(AmgiMotion.standard, value: isRefreshing)
                }
            }
            .padding(AmgiSpacing.lg)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 760 } action: { isWide = $0 }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Loaded") {
    StatsDashboardContent(
        state: .loaded(.sample), period: .constant(.month), onRetry: {},
        streak: StreakSummary(days: 36, comparison: 4), isRefreshing: false
    )
}

#Preview("Failed") {
    StatsDashboardContent(
        state: .failed("The collection is locked."), period: .constant(.month), onRetry: {},
        streak: nil, isRefreshing: false
    )
}
#endif
