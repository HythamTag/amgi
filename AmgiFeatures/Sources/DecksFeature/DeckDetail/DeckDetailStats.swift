//
//  DeckDetailStats.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 16.05.2026.
//

import Foundation
import Theme
import AnkiKit

enum DeckDetailStats {
    /// How many of 100 repeats were right in the last 30 days. `nil` when
    /// there were none.
    static func rightPercent(_ graphs: GraphsSnapshot) -> Int? {
        let month = graphs.trueRetention.month
        let passed = month.youngPassed + month.maturePassed
        let total = passed + month.youngFailed + month.matureFailed
        return total > 0 ? Int((Double(passed) / Double(total) * 100).rounded()) : nil
    }

    // MARK: - Subtitle

    static func buildSubtitle(graphs: GraphsSnapshot, isEmpty: Bool) -> String {
        if isEmpty {
            return ""
        }

        func dayTotal(_ rev: ReviewCountsAndTimes.Reviews) -> Int {
            rev.learn + rev.relearn + rev.young + rev.mature + rev.filtered
        }
        let todayTotal = graphs.reviews.count[0].map(dayTotal) ?? 0
        let startOffset = todayTotal > 0 ? 0 : -1

        // Streak — consecutive review-days backwards from today (or yesterday).
        var streak = 0
        for offset in stride(from: startOffset, through: -59, by: -1) {
            guard let rev = graphs.reviews.count[offset] else { break }
            guard dayTotal(rev) > 0 else { break }
            streak += 1
        }

        // Last-studied — most recent day-offset with reviews.
        var lastOffset: Int? = nil
        for offset in stride(from: 0, through: -59, by: -1) {
            if let rev = graphs.reviews.count[offset], dayTotal(rev) > 0 {
                lastOffset = offset
                break
            }
        }

        let lastStudied: String
        switch lastOffset {
        case nil: lastStudied = L("never")
        case .some(0): lastStudied = L("today")
        case .some(-1): lastStudied = L("yesterday")
        case .some(let off):
            let date = Calendar.current.date(byAdding: .day, value: off, to: Date()) ?? Date()
            lastStudied = date.formatted(.dateTime.month(.abbreviated).day())
        }

        if streak > 0 {
            return L("Last studied \(lastStudied) · \(streak)-day streak")
        } else if lastOffset != nil {
            return L("Last studied \(lastStudied)")
        } else {
            return L("No reviews yet")
        }
    }
}
