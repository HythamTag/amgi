//
//  CardCountsChart.swift
//  StatsCharts
//
//  Created by Vladimir Gusev on 30.03.2026.
//

public import SwiftUI
import Theme
import UI
import Charts
public import AnkiKit

public struct CardCountsChart: View {
    let cardCounts: CardCountsSeries

    public init(cardCounts: CardCountsSeries) {
        self.cardCounts = cardCounts
    }

    @Environment(\.palette) private var palette

    private var chartData: [(name: String, count: Int, color: Color)] {
        let c = cardCounts.excludingInactive
        return [
            (L("New"), Int(c.newCards), palette.cardStateNew),
            (L("Learning"), Int(c.learn), palette.cardStateLearning),
            (L("Learning Again"), Int(c.relearn), palette.cardStateRelearn),
            (L("Almost Known"), Int(c.young), palette.cardStateReview),
            (L("Known"), Int(c.mature), palette.cardStateMature),
            (L("Paused"), Int(c.suspended), palette.cardStateSuspended),
            (L("Not Today"), Int(c.buried), palette.textTertiary),
        ].filter { $0.count > 0 }
    }

    private var total: Int { chartData.reduce(0) { $0 + $1.count } }

    public var body: some View {
        AmgiCard(
            background: .surface,
            cornerRadius: AmgiRadius.inset,
            contentInsets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        ) {
            VStack(alignment: .leading, spacing: 8) {
                ChartHead(title: L("All Your Cards"), about: L("How far each of them is. A known card stays away for three weeks or more."), value: L("\(total) cards"))

                if chartData.isEmpty {
                    Text("Nothing here yet", bundle: .module).foregroundStyle(palette.textSecondary).frame(height: 180)
                } else {
                    Chart(chartData, id: \.name) { item in
                        SectorMark(
                            angle: .value(L("Count"), item.count),
                            innerRadius: .ratio(0.5),
                            angularInset: 1
                        )
                        .foregroundStyle(item.color)
                        .accessibilityLabel(item.name)
                        .accessibilityValue(ChartSpeech.count(item.count, .card))
                    }
                    .frame(height: 200)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 4) {
                        ForEach(chartData, id: \.name) { item in
                            HStack(spacing: 4) {
                                Circle().fill(item.color).frame(width: 8, height: 8)
                                Text(item.name).amgiFont(.caption)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(item.count)").amgiFont(.captionBold).monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    CardCountsChart(cardCounts: .sample)
        .padding()
}
#endif
