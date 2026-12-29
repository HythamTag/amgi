//
//  DeckProgressView.swift
//  DecksFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme
import UI

/// How far the cards are, and what can be done with all of them at once.
struct DeckProgressView: View {
    private enum Sheet: Identifiable {
        case reset, spread
        var id: Self { self }
    }

    @Environment(\.palette) private var palette
    @State private var sheet: Sheet?
    @State private var asksAll: Int?
    @State private var model: DeckProgressModel

    init(deck: DeckInfo) { _model = State(initialValue: DeckProgressModel(deck: deck)) }

    var body: some View {
        List {
            if model.isLoaded {
                Group {
                    if let whole = model.whole { summary(whole) }
                    if !model.parts.isEmpty { parts }
                    changes
                }
                .groupedRows()
            }
        }
        .groupedPage()
        .overlay { if !model.isLoaded, model.error == nil { ProgressView() } }
        .disabled(model.isWorking)
        .overlay(alignment: .bottom) {
            FeedbackToast(feedback: model.done, onUndo: { Task { await model.undo() } }, onDismiss: model.hideDone)
        }
        .animation(AmgiMotion.momentum, value: model.done)
        .task(id: model.generation) { await model.load() }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .reset: ResetSheet(model: model)
            case .spread: SpreadSheet(model: model)
            }
        }
        .alert(L("Ask Everything Again Today?"), isPresented: Binding { asksAll != nil } set: { if !$0 { asksAll = nil } }) {
            Button(L("Ask Again")) { Task { await model.askAllToday() } }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("\(asksAll ?? 0) cards come today. The app keeps what it knows about you, and you still get no more repeats a day than you allow.", bundle: .module)
        }
        .alert(L("That Didn't Work"), isPresented: Binding { model.error != nil } set: { if !$0 { model.clearError() } }) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.error ?? "")
        }
    }

    private func summary(_ whole: DeckProgressModel.Part) -> some View {
        Section {
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                Text("\(whole.progress.knownPercent) % known", bundle: .module)
                    .amgiFont(.sectionHeading)
                CardProgressBar(progress: whole.progress)
                Text("\(whole.progress.known) known, \(whole.progress.learning) learning, \(whole.progress.total) in all", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, AmgiSpacing.xs)
            LabeledContent(L("Right this month")) { Text(whole.rightPercent.map { "\($0) %" } ?? "–") }
            LabeledContent(L("Time a day")) { Text(model.minutesPerDay.map { L("\($0) min") } ?? "–") }
        }
    }

    private var parts: some View {
        Section(L("By Part")) {
            ForEach(model.parts) { part in
                VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                    HStack {
                        Text(part.name)
                        Spacer(minLength: AmgiSpacing.md)
                        Text(detail(part))
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    CardProgressBar(progress: part.progress)
                }
                .padding(.vertical, AmgiSpacing.xxs)
            }
        }
    }

    private func detail(_ part: DeckProgressModel.Part) -> String {
        [L("\(part.progress.total) cards"), part.rightPercent.map { L("\($0) % right") }]
            .compactMap(\.self).joined(separator: ", ")
    }

    private var changes: some View {
        Section {
            ChangeRow(title: L("Start From Zero…"), detail: L("All or some cards become new again."), symbol: "arrow.counterclockwise") {
                sheet = .reset
            }
            .accessibilityIdentifier("progress.reset")
            ChangeRow(title: L("Ask Everything Again Today…"), detail: L("For the days before an exam."), symbol: "calendar") {
                Task { asksAll = await model.countRepeats() }
            }
            ChangeRow(title: L("Spread Over Days…"), detail: L("Moves a pile of late cards to the next days."), symbol: "calendar.badge.clock") {
                sheet = .spread
            }
            if model.paused > 0 {
                ChangeRow(title: L("Bring Back \(model.paused) Paused Cards"), detail: L("With the dates they had."), symbol: "play") {
                    Task { await model.resume() }
                }
            }
            if model.paused < model.whole?.progress.total ?? 0 {
                ChangeRow(title: L("Pause This Deck"), detail: L("The cards stay, but the app asks nothing."), symbol: "pause") {
                    Task { await model.pause() }
                }
            }
        } header: {
            Text("Change All Cards", bundle: .module)
        } footer: {
            Text("You can undo each change right after it.", bundle: .module)
        }
    }
}

private struct ChangeRow: View {
    let title: String
    let detail: String
    let symbol: String
    let action: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Label {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(title).foregroundStyle(palette.textPrimary)
                    Text(detail)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            } icon: {
                Image(systemName: symbol).foregroundStyle(palette.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
    }
}
