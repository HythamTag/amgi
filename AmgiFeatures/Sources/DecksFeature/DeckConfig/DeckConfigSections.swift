//
//  DeckConfigSections.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import SwiftUI
import Theme
import AnkiKit

// Section structs for the deck-options Form. Each is dedicated so SwiftUI can
// skip its body when its inputs don't change — e.g. tapping a Stepper in
// Daily Limits doesn't force the FSRS Weights TextField to re-evaluate.
// Bindings are scoped to exactly the @State each section reads/writes;
// everything else is `let`.

struct PresetSection: View {
    let presetOptions: [DeckConfigsForUpdate.ConfigWithExtra]
    let selectedPresetID: DeckConfigID
    let selectedPresetName: String
    let presetUseCount: Int
    let canDeletePreset: Bool
    let isPresetMutating: Bool
    let hasLoadedConfig: Bool
    let onSelect: (DeckConfig) -> Void
    let onAdd: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Section(L("Preset")) {
            LabeledContent(L("Preset")) {
                Menu {
                    Picker(L("Preset"), selection: Binding(
                        get: { selectedPresetID },
                        set: { newID in
                            guard newID != selectedPresetID,
                                  let target = presetOptions.first(where: { $0.config.id == newID })?.config
                            else { return }
                            onSelect(target)
                        }
                    )) {
                        ForEach(presetOptions, id: \.config.id) { option in
                            Text(option.config.name).tag(option.config.id)
                        }
                    }
                } label: {
                    HStack {
                        Text(selectedPresetName).foregroundStyle(palette.textPrimary)
                        Image(systemName: "chevron.up.chevron.down")
                            .amgiFont(.micro)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .disabled(isPresetMutating || presetOptions.isEmpty)
            }

            LabeledContent(L("Used by")) {
                Text("\(presetUseCount) decks", bundle: .module)
                    .foregroundStyle(palette.textSecondary)
            }

            Menu {
                Button { onAdd() } label: {
                    Label(L("Add Preset…"), systemImage: "plus")
                }
                Button { onRename() } label: {
                    Label(L("Rename Preset…"), systemImage: "pencil")
                }
                .disabled(!hasLoadedConfig)
                Button(role: .destructive) { onDelete() } label: {
                    Label(L("Delete Preset"), systemImage: "trash")
                }
                .disabled(!canDeletePreset)
            } label: {
                if isPresetMutating {
                    HStack { ProgressView().controlSize(.small); Text("Working…", bundle: .module) }
                } else {
                    Label(L("Manage Preset"), systemImage: "slider.horizontal.below.rectangle")
                }
            }
            .disabled(isPresetMutating)
        }
    }
}

struct DailyLimitsSection: View {
    @Binding var newCardsPerDay: Int32
    @Binding var reviewsPerDay: Int32
    @Binding var newCardsIgnoreReviewLimit: Bool
    @Binding var applyAllParentLimits: Bool

    var body: some View {
        Section(L("Daily Limits")) {
            NumberRow(title: L("New cards/day"), value: $newCardsPerDay, range: 0...9999)
            NumberRow(title: L("Reviews/day"), value: $reviewsPerDay, range: 0...9999)
            Toggle(L("New cards ignore review limit"), isOn: $newCardsIgnoreReviewLimit)
            Toggle(L("Apply all parent limits"), isOn: $applyAllParentLimits)
        }
    }
}

struct NewCardsSection: View {
    /// FSRS picks these two intervals itself.
    let fsrsEnabled: Bool
    @Binding var learningStepsText: String
    @Binding var graduatingGoodDays: Int32
    @Binding var graduatingEasyDays: Int32

    var body: some View {
        Section(L("New Cards")) {
            LabeledContent(L("Learning steps")) {
                TextField("1m 10m", text: $learningStepsText)
                    .multilineTextAlignment(.trailing)
                    .amgiFont(.body, .monospaced)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            if !fsrsEnabled {
                NumberRow(title: L("Graduating interval"), value: $graduatingGoodDays, range: 0...9999, unit: L("days"))
                NumberRow(title: L("Easy interval"), value: $graduatingEasyDays, range: 0...9999, unit: L("days"))
            }
        }
    }
}

struct LapsesSection: View {
    @Binding var relearningStepsText: String
    @Binding var leechThreshold: Int32
    @Binding var leechAction: LeechAction

    var body: some View {
        Section(L("After a Wrong Answer")) {
            LabeledContent(L("Steps")) {
                TextField("10m", text: $relearningStepsText)
                    .multilineTextAlignment(.trailing)
                    .amgiFont(.body, .monospaced)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            NumberRow(title: L("Often missed after"), value: $leechThreshold, range: 0...9999)
            Picker(L("An often missed card"), selection: $leechAction) {
                Text("Is paused", bundle: .module).tag(LeechAction.suspend)
                Text("Gets a tag", bundle: .module).tag(LeechAction.tagOnly)
            }
        }
    }
}

struct OrderSection: View {
    @Binding var newCardInsertOrder: NewCardInsertOrder
    @Binding var newCardGatherPriority: NewCardGatherPriority
    @Binding var newCardSortOrder: NewCardSortOrder
    @Binding var newMix: ReviewMix
    @Binding var reviewOrder: ReviewCardOrder
    @Binding var interdayLearningMix: ReviewMix

    var body: some View {
        Section(L("Order")) {
            Picker(L("New card insert order"), selection: $newCardInsertOrder) {
                Text("Sequential (oldest first)", bundle: .module).tag(NewCardInsertOrder.due)
                Text("Random", bundle: .module).tag(NewCardInsertOrder.random)
            }
            Picker(L("New gather priority"), selection: $newCardGatherPriority) {
                Text("Deck", bundle: .module).tag(NewCardGatherPriority.deck)
                Text("Deck, then random questions", bundle: .module).tag(NewCardGatherPriority.deckThenRandomNotes)
                Text("Position — lowest first", bundle: .module).tag(NewCardGatherPriority.lowestPosition)
                Text("Position — highest first", bundle: .module).tag(NewCardGatherPriority.highestPosition)
                Text("Random questions", bundle: .module).tag(NewCardGatherPriority.randomNotes)
                Text("Random cards", bundle: .module).tag(NewCardGatherPriority.randomCards)
            }
            Picker(L("New card sort order"), selection: $newCardSortOrder) {
                Text("Card template, then gather order", bundle: .module).tag(NewCardSortOrder.template)
                Text("Gather order", bundle: .module).tag(NewCardSortOrder.noSort)
                Text("Card template, then random", bundle: .module).tag(NewCardSortOrder.templateThenRandom)
                Text("Random question, then its cards", bundle: .module).tag(NewCardSortOrder.randomNoteThenTemplate)
                Text("Random", bundle: .module).tag(NewCardSortOrder.randomCard)
            }
            Picker(L("New/review mix"), selection: $newMix) {
                Text("Mix with reviews", bundle: .module).tag(ReviewMix.mixWithReviews)
                Text("After reviews", bundle: .module).tag(ReviewMix.afterReviews)
                Text("Before reviews", bundle: .module).tag(ReviewMix.beforeReviews)
            }
            Picker(L("Review order"), selection: $reviewOrder) {
                Text("Mixed by day", bundle: .module).tag(ReviewCardOrder.day)
                Text("Day, then deck", bundle: .module).tag(ReviewCardOrder.dayThenDeck)
                Text("Deck, then day", bundle: .module).tag(ReviewCardOrder.deckThenDay)
                Text("Short breaks first", bundle: .module).tag(ReviewCardOrder.intervalsAscending)
                Text("Long breaks first", bundle: .module).tag(ReviewCardOrder.intervalsDescending)
                Text("Best known first", bundle: .module).tag(ReviewCardOrder.retrievabilityDescending)
                Text("Random", bundle: .module).tag(ReviewCardOrder.random)
            }
            Picker(L("Cards in learning"), selection: $interdayLearningMix) {
                Text("Mix with reviews", bundle: .module).tag(ReviewMix.mixWithReviews)
                Text("After reviews", bundle: .module).tag(ReviewMix.afterReviews)
                Text("Before reviews", bundle: .module).tag(ReviewMix.beforeReviews)
            }
        }
    }
}

struct BurySection: View {
    @Binding var buryNew: Bool
    @Binding var buryReviews: Bool
    @Binding var buryInterdayLearning: Bool

    var body: some View {
        Section {
            Toggle(L("New cards"), isOn: $buryNew)
            Toggle(L("Cards you know"), isOn: $buryReviews)
            Toggle(L("Cards in learning"), isOn: $buryInterdayLearning)
        } footer: {
            Text("One question can make several cards, for example forwards and backwards. On: only one of these sister cards comes on the same day.", bundle: .module)
        }
    }
}

struct TimerSection: View {
    @Binding var showTimer: Bool
    @Binding var capAnswerTimeToSecs: Int32
    @Binding var stopTimerOnAnswer: Bool

    var body: some View {
        Section {
            NumberRow(title: L("Max answer seconds"), value: $capAnswerTimeToSecs, range: 1...7200)
            Toggle(L("Show answer timer"), isOn: $showTimer)
            if showTimer { Toggle(L("Stop timer on answer"), isOn: $stopTimerOnAnswer) }
        } header: {
            Text("Answer timer", bundle: .module)
        } footer: {
            Text("Time beyond the maximum does not count as study time, for example when a card stays open during a break.", bundle: .module)
        }
    }
}

struct AudioSection: View {
    @Binding var playsAudioAutomatically: Bool
    @Binding var replaysQuestionWithAnswer: Bool

    var body: some View {
        Section(L("Audio")) {
            Toggle(L("Play audio automatically"), isOn: $playsAudioAutomatically)
            Toggle(L("Replay the question with the answer"), isOn: $replaysQuestionWithAnswer)
        }
    }
}

struct AdvancedSection: View {
    let fsrsEnabled: Bool
    @Binding var maximumReviewIntervalDays: Int32
    @Binding var intervalMultiplierPercent: Double
    @Binding var hardMultiplierPercent: Double
    @Binding var easyMultiplierPercent: Double

    var body: some View {
        Section {
            NumberRow(title: L("Maximum review interval"), value: $maximumReviewIntervalDays, range: 1...36500, unit: L("days"))
            if !fsrsEnabled {
                LabeledSlider(
                    label: L("Interval multiplier"),
                    value: $intervalMultiplierPercent,
                    in: 50...200,
                    step: 1,
                    valueText: "\(Int(intervalMultiplierPercent))%"
                )
                LabeledSlider(
                    label: L("Hard multiplier"),
                    value: $hardMultiplierPercent,
                    in: 80...200,
                    step: 1,
                    valueText: "\(Int(hardMultiplierPercent))%"
                )
                LabeledSlider(
                    label: L("Easy multiplier"),
                    value: $easyMultiplierPercent,
                    in: 100...300,
                    step: 1,
                    valueText: "\(Int(easyMultiplierPercent))%"
                )
            }
        } header: {
            Text("Intervals", bundle: .module)
        }
    }
}

struct FsrsSection: View {
    @Binding var fsrsEnabled: Bool
    @Binding var desiredRetentionPercent: Double
    @Binding var historicalRetentionPercent: Double
    @Binding var fsrsHealthCheck: Bool
    @Binding var fsrsWeightsText: String
    let isOptimizingFsrs: Bool
    let onOptimizeCurrent: () -> Void
    let onCancelOptimize: () -> Void
    let onOpenSimulatorReview: () -> Void
    let onOpenSimulatorWorkload: () -> Void
    let onOptimizeAll: () -> Void

    var body: some View {
        Section(L("FSRS")) {
            Toggle(L("Enable FSRS"), isOn: $fsrsEnabled)
            if fsrsEnabled { controls }
        }
    }

    @ViewBuilder
    private var controls: some View {
        LabeledSlider(
            label: L("Desired retention"),
            value: $desiredRetentionPercent,
            in: 70...97,
            step: 1,
            valueText: "\(Int(desiredRetentionPercent))%"
        )
        LabeledSlider(
            label: L("Historical retention"),
            value: $historicalRetentionPercent,
            in: 70...100,
            step: 1,
            valueText: "\(Int(historicalRetentionPercent))%"
        )
        Toggle(L("Run FSRS health check on save"), isOn: $fsrsHealthCheck)

        VStack(alignment: .leading, spacing: 6) {
            Text("Weights", bundle: .module).amgiFont(.body)
            TextField(
                L("Space- or comma-separated parameters"),
                text: $fsrsWeightsText,
                axis: .vertical
            )
            .lineLimit(2...6)
            .amgiFont(.caption, .monospaced)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
        }

        Button(action: onOptimizeCurrent) {
            HStack {
                if isOptimizingFsrs { ProgressView().controlSize(.small) }
                Text(isOptimizingFsrs ? "Optimizing…" : "Optimize Weights", bundle: .module)
            }
        }
        .disabled(isOptimizingFsrs)

        if isOptimizingFsrs {
            Button(L("Cancel"), role: .cancel, action: onCancelOptimize)
        }

        Button(action: onOpenSimulatorReview) {
            Label(L("Open FSRS Simulator"), systemImage: "chart.line.uptrend.xyaxis")
        }
        .disabled(isOptimizingFsrs)

        Button(action: onOpenSimulatorWorkload) {
            Label(L("Help Me Decide (Workload)"), systemImage: "scale.3d")
        }
        .disabled(isOptimizingFsrs)

        Button(action: onOptimizeAll) {
            HStack {
                if isOptimizingFsrs { ProgressView().controlSize(.small) }
                Text("Optimize All Presets", bundle: .module)
            }
        }
        .disabled(isOptimizingFsrs)
    }
}

struct EasyDaysSection: View {
    @Binding var easyDayPercentages: [Double]

    var body: some View {
        Section {
            ForEach(0..<7, id: \.self) { idx in
                Picker(Self.weekdayLabel(idx), selection: workload(on: idx)) {
                    Text("Normal", bundle: .module).tag(100.0)
                    Text("Reduced", bundle: .module).tag(50.0)
                    Text("Minimum", bundle: .module).tag(0.0)
                }
            }
        } header: {
            Text("Easy Days", bundle: .module)
        } footer: {
            Text("Choose the days on which you want fewer reviews.", bundle: .module)
        }
    }

    /// Anki stores easyDaysPercentages indexed Mon=0..Sun=6. Use fixed
    /// short labels rather than `Calendar.shortWeekdaySymbols` so the UI
    /// order matches the underlying storage regardless of locale.
    static func weekdayLabel(_ idx: Int) -> String {
        [L("Monday"), L("Tuesday"), L("Wednesday"), L("Thursday"), L("Friday"), L("Saturday"), L("Sunday")][idx]
    }
}

struct ApplySection: View {
    @Binding var applyToChildren: Bool

    var body: some View {
        Section {
            Toggle(L("Apply to subdecks"), isOn: $applyToChildren)
        } footer: {
            Text("Settings will be applied to this deck and any nested subdecks that share its preset.", bundle: .module)
        }
    }
}

/// A whole number to type, with a stepper for small changes.
struct NumberRow: View {
    let title: String
    @Binding var value: Int32
    let range: ClosedRange<Int32>
    var unit: String?

    @Environment(\.palette) private var palette

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: AmgiSpacing.sm) {
                TextField(title, text: text)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .foregroundStyle(palette.textPrimary)
                    .labelsHidden()
                if let unit { Text(unit) }
                Stepper(title, value: $value, in: range)
                    .labelsHidden()
            }
        }
    }

    /// Text instead of a formatted value: the latter arrives only when the
    /// field loses focus, which is too late for a tap on Save. The lower bound
    /// has to wait for saving, or "3" could not be deleted to type "5".
    private var text: Binding<String> {
        Binding {
            String(value)
        } set: {
            value = min(Int32($0.filter(\.isWholeNumber).suffix(6)) ?? 0, range.upperBound)
        }
    }
}

/// Reused across sections: "<label> ...... <valueText>" with a slider below.
struct LabeledSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let valueText: String

    @Environment(\.palette) private var palette

    init(label: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, valueText: String) {
        self.label = label
        self._value = value
        self.range = range
        self.step = step
        self.valueText = valueText
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(valueText).foregroundStyle(palette.textSecondary)
            }
            Slider(value: $value, in: range, step: step)
        }
    }
}

private extension EasyDaysSection {
    func workload(on day: Int) -> Binding<Double> {
        Binding {
            let value = easyDayPercentages[day]
            return value == 100 || value == 0 ? value : 50
        } set: {
            easyDayPercentages[day] = $0
        }
    }
}
