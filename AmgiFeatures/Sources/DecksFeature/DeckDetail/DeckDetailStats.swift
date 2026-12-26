//
//  DeckDetailStats.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 16.05.2026.
//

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
}
