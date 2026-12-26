//
//  DeckConfigSections.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import AnkiKit
import SwiftUI
import Theme
import UI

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
        Section {
            LabeledContent(L("Set of Options")) {
                Menu {
                    Picker(L("Set of Options"), selection: Binding(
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
                    Label(L("New Set…"), systemImage: "plus")
                }
                Button { onRename() } label: {
                    Label(L("Rename This Set…"), systemImage: "pencil")
                }
                .disabled(!hasLoadedConfig)
                Button(role: .destructive) { onDelete() } label: {
                    Label(L("Delete This Set"), systemImage: "trash")
                }
                .disabled(!canDeletePreset)
            } label: {
                if isPresetMutating {
                    HStack { ProgressView().controlSize(.small); Text("Working…", bundle: .module) }
                } else {
                    Label(L("Change the Sets"), systemImage: "slider.horizontal.below.rectangle")
                }
            }
            .disabled(isPresetMutating)
        } footer: {
            Text("These options are kept as a set. Several decks can share one set: what you change here changes for all of them.", bundle: .module)
        }
    }
}

struct DailyLimitsSection: View {
    @Binding var newCardsPerDay: Int32
    @Binding var reviewsPerDay: Int32
    @Binding var newCardsIgnoreReviewLimit: Bool
    @Binding var applyAllParentLimits: Bool

    var body: some View {
        Section(L("How Many Cards a Day")) {
            NumberRow(title: L("New cards"), value: $newCardsPerDay, range: 0...9999)
            NumberRow(title: L("Cards to repeat"), value: $reviewsPerDay, range: 0...9999)
            Toggle(L("New cards even when many wait to be repeated"), isOn: $newCardsIgnoreReviewLimit)
            Toggle(L("The limits of the decks above count too"), isOn: $applyAllParentLimits)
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
        Section {
            LabeledContent(L("First times")) {
                TextField("1m 10m", text: $learningStepsText)
                    .multilineTextAlignment(.trailing)
                    .amgiFont(.body, .monospaced)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            if !fsrsEnabled {
                NumberRow(title: L("Break after “Good”"), value: $graduatingGoodDays, range: 0...9999, unit: L("days"))
                NumberRow(title: L("Break after “Easy”"), value: $graduatingEasyDays, range: 0...9999, unit: L("days"))
            }
        } header: {
            Text("New Cards", bundle: .module)
        } footer: {
            Text("When a new card comes again. 1m 10m means: after 1 minute, then after 10 minutes. Use h for hours and d for days.", bundle: .module)
        }
    }
}

struct LapsesSection: View {
    @Binding var relearningStepsText: String
    @Binding var leechThreshold: Int32
    @Binding var leechAction: LeechAction

    var body: some View {
        Section(L("After a Wrong Answer")) {
            LabeledContent(L("Comes again after")) {
                TextField("10m", text: $relearningStepsText)
                    .multilineTextAlignment(.trailing)
                    .amgiFont(.body, .monospaced)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            NumberRow(title: L("Often missed after"), value: $leechThreshold, range: 0...9999, unit: L("wrong answers"))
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
        Section {
            Picker(L("Added cards are put"), selection: $newCardInsertOrder) {
                Text("In the order you add them", bundle: .module).tag(NewCardInsertOrder.due)
                Text("Mixed", bundle: .module).tag(NewCardInsertOrder.random)
            }
            Picker(L("New cards are taken"), selection: $newCardGatherPriority) {
                Text("Deck by deck", bundle: .module).tag(NewCardGatherPriority.deck)
                Text("Deck by deck, mixed", bundle: .module).tag(NewCardGatherPriority.deckThenRandomNotes)
                Text("First added first", bundle: .module).tag(NewCardGatherPriority.lowestPosition)
                Text("Last added first", bundle: .module).tag(NewCardGatherPriority.highestPosition)
                Text("Mixed, sister cards together", bundle: .module).tag(NewCardGatherPriority.randomNotes)
                Text("Mixed", bundle: .module).tag(NewCardGatherPriority.randomCards)
            }
            Picker(L("Then they are shown"), selection: $newCardSortOrder) {
                Text("By kind of card", bundle: .module).tag(NewCardSortOrder.template)
                Text("As they were taken", bundle: .module).tag(NewCardSortOrder.noSort)
                Text("By kind of card, mixed", bundle: .module).tag(NewCardSortOrder.templateThenRandom)
                Text("Mixed, sister cards one after the other", bundle: .module).tag(NewCardSortOrder.randomNoteThenTemplate)
                Text("Mixed", bundle: .module).tag(NewCardSortOrder.randomCard)
            }
            Picker(L("New cards come"), selection: $newMix) {
                Text("Between the others", bundle: .module).tag(ReviewMix.mixWithReviews)
                Text("After the others", bundle: .module).tag(ReviewMix.afterReviews)
                Text("Before the others", bundle: .module).tag(ReviewMix.beforeReviews)
            }
            Picker(L("Cards to repeat come"), selection: $reviewOrder) {
                Text("By day, mixed", bundle: .module).tag(ReviewCardOrder.day)
                Text("By day, then by deck", bundle: .module).tag(ReviewCardOrder.dayThenDeck)
                Text("By deck, then by day", bundle: .module).tag(ReviewCardOrder.deckThenDay)
                Text("Short breaks first", bundle: .module).tag(ReviewCardOrder.intervalsAscending)
                Text("Long breaks first", bundle: .module).tag(ReviewCardOrder.intervalsDescending)
                Text("Best known first", bundle: .module).tag(ReviewCardOrder.retrievabilityDescending)
                Text("Mixed", bundle: .module).tag(ReviewCardOrder.random)
            }
            Picker(L("Cards you are still learning"), selection: $interdayLearningMix) {
                Text("Between the others", bundle: .module).tag(ReviewMix.mixWithReviews)
                Text("After the others", bundle: .module).tag(ReviewMix.afterReviews)
                Text("Before the others", bundle: .module).tag(ReviewMix.beforeReviews)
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
            Toggle(L("Cards you are still learning"), isOn: $buryInterdayLearning)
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
            NumberRow(title: L("Longest time for a card"), value: $capAnswerTimeToSecs, range: 1...7200, unit: L("seconds"))
            Toggle(L("Show a clock"), isOn: $showTimer)
            if showTimer { Toggle(L("The clock stops at the answer"), isOn: $stopTimerOnAnswer) }
        } header: {
            Text("Clock", bundle: .module)
        } footer: {
            Text("More than this does not count as study time, for example when a card stays open during a break.", bundle: .module)
        }
    }
}

struct AudioSection: View {
    @Binding var playsAudioAutomatically: Bool
    @Binding var replaysQuestionWithAnswer: Bool

    var body: some View {
        Section(L("Sound")) {
            Toggle(L("Play the sound of a card at once"), isOn: $playsAudioAutomatically)
            Toggle(L("Play the question again with the answer"), isOn: $replaysQuestionWithAnswer)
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
            NumberRow(title: L("Longest break"), value: $maximumReviewIntervalDays, range: 1...36500, unit: L("days"))
            if !fsrsEnabled {
                LabeledSlider(
                    label: L("Length of all breaks"),
                    value: $intervalMultiplierPercent,
                    in: 50...200,
                    step: 1,
                    valueText: "\(Int(intervalMultiplierPercent))%"
                )
                LabeledSlider(
                    label: L("After “Hard”"),
                    value: $hardMultiplierPercent,
                    in: 80...200,
                    step: 1,
                    valueText: "\(Int(hardMultiplierPercent))%"
                )
                LabeledSlider(
                    label: L("More after “Easy”"),
                    value: $easyMultiplierPercent,
                    in: 100...300,
                    step: 1,
                    valueText: "\(Int(easyMultiplierPercent))%"
                )
            }
        } footer: {
            Text("A break is the time until a card comes again. 100% leaves it as it is.", bundle: .module)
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
        Section(L("My Memory")) {
            Toggle(L("Learn from my answers (FSRS)"), isOn: $fsrsEnabled)
            if fsrsEnabled { controls }
        }
    }

    @ViewBuilder
    private var controls: some View {
        LabeledSlider(
            label: L("How sure do you want to be?"),
            value: $desiredRetentionPercent,
            in: 70...97,
            step: 1,
            valueText: "\(Int(desiredRetentionPercent))%"
        )
        LabeledSlider(
            label: L("How much did you know before?"),
            value: $historicalRetentionPercent,
            in: 70...100,
            step: 1,
            valueText: "\(Int(historicalRetentionPercent))%"
        )
        Toggle(L("Check my answers first"), isOn: $fsrsHealthCheck)

        VStack(alignment: .leading, spacing: 6) {
            Text("The numbers behind it", bundle: .module).amgiFont(.body)
            TextField(
                L("Numbers with a space between them"),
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
                Text(isOptimizingFsrs ? "Reading your answers…" : "Fit the Times to My Answers", bundle: .module)
            }
        }
        .disabled(isOptimizingFsrs)

        if isOptimizingFsrs {
            Button(L("Cancel"), role: .cancel, action: onCancelOptimize)
        }

        Button(action: onOpenSimulatorReview) {
            Label(L("What the Next Months Look Like"), systemImage: "chart.line.uptrend.xyaxis")
        }
        .disabled(isOptimizingFsrs)

        Button(action: onOpenSimulatorWorkload) {
            Label(L("How Much Work Is It?"), systemImage: "scale.3d")
        }
        .disabled(isOptimizingFsrs)

        Button(action: onOptimizeAll) {
            HStack {
                if isOptimizingFsrs { ProgressView().controlSize(.small) }
                Text("Fit the Times of All Sets", bundle: .module)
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
                    Text("Fewer cards", bundle: .module).tag(50.0)
                    Text("As few as possible", bundle: .module).tag(0.0)
                }
            }
        } header: {
            Text("Easy Days", bundle: .module)
        } footer: {
            Text("Choose the days on which you want fewer cards.", bundle: .module)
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
            Toggle(L("Also for the Decks Inside"), isOn: $applyToChildren)
        } footer: {
            Text("The decks inside this one get these times too, when they share its set of options.", bundle: .module)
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
