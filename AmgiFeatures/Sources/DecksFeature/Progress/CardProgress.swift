//
//  CardProgress.swift
//  DecksFeature
//

package import AnkiKit
package import SwiftUI
import Theme

/// How far the cards of a deck are.
package struct CardProgress: Equatable, Sendable {
    package var known = 0
    package var learning = 0
    package var total = 0

    package init(known: Int = 0, learning: Int = 0, total: Int = 0) {
        self.known = known
        self.learning = learning
        self.total = total
    }

    package init(_ counts: CardCountsSeries.Counts) {
        known = counts.mature
        learning = counts.young + counts.learn + counts.relearn
        total = counts.total
    }

    var knownPercent: Int { total == 0 ? 0 : known * 100 / total }
}

/// Green is known, orange is being learned, the rest is new.
package struct CardProgressBar: View {
    private let progress: CardProgress

    @Environment(\.palette) private var palette

    package init(progress: CardProgress) { self.progress = progress }

    package var body: some View {
        GeometryReader { space in
            HStack(spacing: 0) {
                palette.positive.frame(width: width(progress.known, in: space.size.width))
                palette.warning.frame(width: width(progress.learning, in: space.size.width))
                Spacer(minLength: 0)
            }
        }
        .frame(height: 6)
        .background(palette.border)
        .clipShape(.capsule)
        .accessibilityElement()
        .accessibilityLabel(L("\(progress.known) known, \(progress.learning) learning, \(progress.total) in all"))
    }

    private func width(_ part: Int, in whole: CGFloat) -> CGFloat {
        whole * CGFloat(part) / CGFloat(max(progress.total, 1))
    }
}
