//
//  DeckConfigView.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import SwiftUI
import Theme
import UI
import AnkiKit
import AnkiClients
import Dependencies

/// Per-deck study options. The editable state and all load/save plumbing
/// live in `DeckConfigModel`; this Container binds each form section to
/// `$model.field` and translates engine outcomes into `destination`
/// transitions. Each form section lives in `DeckConfigSections.swift` so
/// SwiftUI can diff the section in isolation and `body` stays readable.
/// Modal presentation (alert + sheet) is driven by a single
/// `DeckConfigDestination?`, applied via the `DeckConfigPresentations`
/// modifier. See the Decks preview-decoupling spec.
struct DeckConfigView: View {
    let deckId: DeckID
    let deckName: String
    let onDismiss: () -> Void

    @State private var model: DeckConfigModel

    init(deckId: DeckID, deckName: String, onDismiss: @escaping () -> Void) {
        self.deckId = deckId
        self.deckName = deckName
        self.onDismiss = onDismiss
        _model = State(wrappedValue: DeckConfigModel(deckId: deckId, deckName: deckName))
    }

    var body: some View {
        formContent
            .navigationTitle(L("Deck Options"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .interactiveDismissDisabled(model.hasUnsavedChanges)
            .modifier(DeckConfigPresentations(
                destination: $model.destination,
                currentAlert: model.currentAlert,
                alertTitle: model.alertTitle,
                newPresetName: $model.newPresetName,
                renamePresetDraft: $model.renamePresetDraft,
                currentPresetName: model.currentPresetName,
                deletingPresetName: model.currentPresetName,
                fallbackPresetName: model.deleteFallbackPresetName,
                onCreate: { await model.createPreset() },
                onRename: { await model.renamePreset() },
                onDelete: { Task { await model.deletePreset() } },
                onDiscard: onDismiss
            ))
            // Also runs on the way back from an inner page. Loading again would
            // throw away what was changed there.
            .task { if !model.hasLoadedConfig { await model.loadConfig() } }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L("Cancel")) { attemptDismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(L("Save")) { Task { if await model.saveConfig() { onDismiss() } } }
                .disabled(!model.hasLoadedConfig || model.isSaving)
        }
    }

    @ViewBuilder
    private var formContent: some View {
        if model.isLoading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let loadError = model.loadError {
            ContentUnavailableView {
                Label(L("Couldn't Load the Options"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(loadError)
            } actions: {
                Button(L("Retry")) { Task { await model.loadConfig() } }
            }
        } else {
            OptionsPage { mainSections }
        }
    }

    @ViewBuilder
    private var mainSections: some View {
        PresetSection(
            presetOptions: model.presetOptions,
            selectedPresetID: model.selectedPresetID,
            selectedPresetName: model.currentPresetName ?? "—",
            presetUseCount: model.presetUseCount,
            canDeletePreset: model.canDeletePreset,
            isPresetMutating: model.isPresetMutating,
            hasLoadedConfig: model.hasLoadedConfig,
            onSelect: { target in Task { await model.selectPreset(target) } },
            onAdd: {
                model.newPresetName = ""
                model.destination = .prompt(.createPreset)
            },
            onRename: {
                model.renamePresetDraft = model.currentPresetName ?? ""
                model.destination = .prompt(.renamePreset)
            },
            onDelete: { model.destination = .alert(.deletePresetConfirm) }
        )
        DailyLimitsSection(
            newCardsPerDay: $model.newCardsPerDay,
            reviewsPerDay: $model.reviewsPerDay,
            newCardsIgnoreReviewLimit: $model.newCardsIgnoreReviewLimit,
            applyAllParentLimits: $model.applyAllParentLimits
        )
        NewCardsSection(
            fsrsEnabled: model.fsrsEnabled,
            learningStepsText: $model.learningStepsText,
            graduatingGoodDays: $model.graduatingGoodDays,
            graduatingEasyDays: $model.graduatingEasyDays
        )
        LapsesSection(
            relearningStepsText: $model.relearningStepsText,
            leechThreshold: $model.leechThreshold,
            leechAction: $model.leechAction
        )
        FsrsSection(
            fsrsEnabled: $model.fsrsEnabled,
            desiredRetentionPercent: $model.desiredRetentionPercent,
            historicalRetentionPercent: $model.historicalRetentionPercent,
            fsrsHealthCheck: $model.fsrsHealthCheck,
            fsrsWeightsText: $model.fsrsWeightsText,
            isOptimizingFsrs: model.isOptimizingFsrs,
            onOptimizeCurrent: { Task { await model.optimizeCurrentPreset() } },
            onCancelOptimize: { model.cancelOptimize() },
            onOpenSimulatorReview: { model.openSimulator(mode: .review) },
            onOpenSimulatorWorkload: { model.openSimulator(mode: .workload) },
            onOptimizeAll: { Task { await model.optimizeAllPresets() } }
        )
        moreSection
        ApplySection(applyToChildren: $model.applyToChildren)
    }

    /// What most decks never change, one page each.
    private var moreSection: some View {
        Section(L("More Options")) {
            NavigationLink(L("Display Order")) { orderPage }
            NavigationLink(L("Bury siblings")) {
                OptionsPage {
                    BurySection(
                        buryNew: $model.buryNew,
                        buryReviews: $model.buryReviews,
                        buryInterdayLearning: $model.buryInterdayLearning
                    )
                }
                .navigationTitle(L("Bury siblings"))
            }
            // FSRS spreads the reviews; without it these days mean nothing.
            if model.fsrsEnabled {
                NavigationLink(L("Easy Days")) {
                    OptionsPage { EasyDaysSection(easyDayPercentages: $model.easyDayPercentages) }
                        .navigationTitle(L("Easy Days"))
                }
            }
            NavigationLink(L("Timer and Audio")) { timerPage }
            NavigationLink(L("Intervals")) {
                OptionsPage {
                    AdvancedSection(
                        fsrsEnabled: model.fsrsEnabled,
                        maximumReviewIntervalDays: $model.maximumReviewIntervalDays,
                        intervalMultiplierPercent: $model.intervalMultiplierPercent,
                        hardMultiplierPercent: $model.hardMultiplierPercent,
                        easyMultiplierPercent: $model.easyMultiplierPercent
                    )
                }
                .navigationTitle(L("Intervals"))
            }
        }
    }

    private var orderPage: some View {
        OptionsPage {
            OrderSection(
                newCardInsertOrder: $model.newCardInsertOrder,
                newCardGatherPriority: $model.newCardGatherPriority,
                newCardSortOrder: $model.newCardSortOrder,
                newMix: $model.newMix,
                reviewOrder: $model.reviewOrder,
                interdayLearningMix: $model.interdayLearningMix
            )
        }
        .navigationTitle(L("Display Order"))
    }

    private var timerPage: some View {
        OptionsPage {
            TimerSection(
                showTimer: $model.showTimer,
                capAnswerTimeToSecs: $model.capAnswerTimeToSecs,
                stopTimerOnAnswer: $model.stopTimerOnAnswer
            )
            AudioSection(
                playsAudioAutomatically: $model.playsAudioAutomatically,
                replaysQuestionWithAnswer: $model.replaysQuestionWithAnswer
            )
        }
        .navigationTitle(L("Timer and Audio"))
    }

    private func attemptDismiss() {
        if model.hasUnsavedChanges {
            model.destination = .alert(.discardChanges)
        } else {
            onDismiss()
        }
    }
}

private struct OptionsPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        Form {
            Group { content() }
                .groupedRows()
        }
        .groupedPage()
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    let _ = prepareDependencies {
        let config = DeckConfig(
            id: DeckConfigID(1),
            name: "Default",
            config: .init(
                learnSteps: [1, 10],
                relearnSteps: [10],
                newPerDay: 20,
                reviewsPerDay: 200,
                graduatingIntervalGood: 1,
                graduatingIntervalEasy: 4,
                leechThreshold: 8,
                desiredRetention: 0.9,
                historicalRetention: 0.9
            )
        )
        $0.deckClient.getDeckConfig = { _ in config }
        $0.deckClient.fetchDeckConfigContext = { _ in
            DeckConfigsForUpdate(
                allConfig: [DeckConfigsForUpdate.ConfigWithExtra(config: config, useCount: 12)],
                currentDeck: DeckConfigsForUpdate.CurrentDeck(name: "Japanese", configID: config.id),
                defaults: config
            )
        }
    }
    return NavigationStack {
        DeckConfigView(deckId: DeckID(1), deckName: "Japanese", onDismiss: {})
    }
}
#endif
