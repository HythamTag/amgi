//
//  PointsControl.swift
//  SubjectsFeature
//

import SwiftUI
import Theme

extension Double {
    /// "4" and "4.5", and never "4.0".
    var points: String { formatted(.number.precision(.fractionLength(0...1))) }
    /// "1 point", "4.5 points"
    var pointsText: String { self == 1 ? L("1 point") : L("\(points) points") }
}

/// The points for one answer: none, all, or something between.
struct PointsControl: View {
    let question: ExamTry.Question
    let onGive: (Double) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.sm) {
            Button(L("None")) { onGive(0) }
                .accessibilityIdentifier("exam.points.none")
            step("minus", L("Less")) { onGive((question.got ?? question.points) - 0.5) }
                .disabled(question.got == 0)
            Text(question.got.map(\.points) ?? "–")
                .amgiFont(.cardTitle, .monospacedDigits)
                .foregroundStyle(palette.textPrimary)
                .frame(minWidth: 40)
                .accessibilityLabel(L("Your points"))
                .accessibilityValue(question.got.map(\.points) ?? L("Not checked yet"))
            step("plus", L("More")) { onGive((question.got ?? 0) + 0.5) }
                .disabled(question.got == question.points)
            Button(L("All \(question.points.points)")) { onGive(question.points) }
                .accessibilityIdentifier("exam.points.all")
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
    }

    private func step(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .buttonRepeatBehavior(.enabled)
    }
}

/// One question after the other, with its points, below the answers.
struct ExamPointsBar: View {
    let run: ExamRun
    /// Not where the sum stands on the page already.
    var showsSum = true
    /// Makes a card of a question that was missed. `nil` where it is one.
    var onCard: (() -> Void)?
    let onList: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let layout = sizeClass == .compact ? AnyLayout(VStackLayout(spacing: AmgiSpacing.sm)) : AnyLayout(HStackLayout(spacing: AmgiSpacing.lg))
        layout {
            if let question = run.question {
                HStack(spacing: AmgiSpacing.sm) {
                    go(-1, "chevron.left", L("Question Before"))
                    Button(action: onList) {
                        VStack(spacing: 0) {
                            Text(question.title)
                                .amgiFont(.bodyEmphasis)
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Text("\(run.open + 1) of \(run.exam.questions.count)", bundle: .module)
                                .amgiFont(.micro, .monospacedDigits)
                                .foregroundStyle(palette.textSecondary)
                        }
                        .frame(maxWidth: 220)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L("Shows all questions"))
                    .accessibilityIdentifier("exam.points.list")
                    go(1, "chevron.right", L("Next Question"))
                }
                PointsControl(question: question) { run.give($0, to: question.id) }
                if question.isMissed, let onCard {
                    Button(L("Make a Card"), systemImage: "rectangle.stack.badge.plus", action: onCard)
                        .buttonStyle(.bordered)
                        .accessibilityHint(L("Circle the question, then its answer"))
                        .accessibilityIdentifier("exam.card")
                }
            } else {
                Button(L("Add a Question"), systemImage: "plus") { run.addQuestion() }
                    .buttonStyle(.bordered)
            }
            if showsSum {
                Text("\(run.exam.got.points) of \(run.exam.points.points) points", bundle: .module)
                    .amgiFont(.bodyEmphasis, .monospacedDigits)
                    .foregroundStyle(palette.textPrimary)
                    .fixedSize()
            }
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.sm)
        .amgiMaterial(.regular, in: .rect(cornerRadius: AmgiRadius.card))
        .padding(AmgiSpacing.md)
    }

    private func go(_ step: Int, _ symbol: String, _ title: String) -> some View {
        Button(title, systemImage: symbol) { run.go(to: run.open + step) }
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
            .disabled(!run.exam.questions.indices.contains(run.open + step))
    }
}
