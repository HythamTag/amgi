//
//  MissedCardSheet.swift
//  ReviewFeature
//

import AnkiKit
import ReviewCore
import SwiftUI
import Theme
import UI

/// Comes when a card was forgotten so often that the card is worth a look.
struct MissedCardSheet: View {
    enum Choice {
        case edit, slide, pause, bringBack
    }

    let card: MissedCard
    let hasSlides: Bool
    /// The sheet is closed by then.
    let onChoose: (Choice) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private var question: String {
        let fields = card.note.flds.components(separatedBy: "\u{1f}")
        return CardText.line(fields[CardText.questionField(of: fields, first: 0)])
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                        Text("You missed this card \(card.misses) times", bundle: .module)
                            .amgiFont(.sectionHeading)
                            .foregroundStyle(palette.textPrimary)
                        Text(card.isPaused
                            ? L("Maybe the card is the problem, not you. It is paused now, so it doesn\u{2019}t cost you more time.")
                            : L("Maybe the card is the problem, not you."))
                            .amgiFont(.body)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .listRowBackground(Color.clear)
                    // At the very edge the first letter is cut.
                    .listRowInsets(EdgeInsets(top: AmgiSpacing.xs, leading: AmgiSpacing.lg, bottom: 0, trailing: AmgiSpacing.lg))
                }
                Section {
                    if !question.isEmpty {
                        Text(verbatim: question).amgiFont(.body).foregroundStyle(palette.textPrimary).lineLimit(3)
                    }
                    choice(.edit, L("Change the Card"), detail: L("Make it shorter, or add a trick to remember"), "pencil")
                    if hasSlides { choice(.slide, L("Look at the Slide Again"), detail: nil, "doc.text.image") }
                    if card.isPaused {
                        choice(.bringBack, L("Study It Again"), detail: L("Ends the pause"), "play.circle")
                    } else {
                        choice(.pause, L("Leave It for a Week"), detail: nil, "calendar")
                    }
                }
                .groupedRows()
            }
            .groupedPage()
            // Most people only want to go on: never below the edge.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button { dismiss() } label: {
                    Text("Go On", bundle: .module)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(palette.accentFill, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.pressScale)
                .accessibilityIdentifier("missed.goOn")
                .padding(.horizontal, AmgiSpacing.lg)
                .padding(.vertical, AmgiSpacing.md)
                .background(palette.background)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .presentationDetents([.fraction(0.75), .large])
        .accessibilityIdentifier("review.missed")
    }

    private func choice(_ choice: Choice, _ title: String, detail: String?, _ symbol: String) -> some View {
        Button {
            onChoose(choice)
            dismiss()
        } label: {
            Label {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(title).foregroundStyle(palette.textPrimary)
                    if let detail { Text(detail).amgiFont(.caption).foregroundStyle(palette.textSecondary) }
                }
            } icon: {
                Image(systemName: symbol).foregroundStyle(palette.accent)
            }
        }
    }
}
