//
//  ResetSheet.swift
//  DecksFeature
//

import AnkiKit
import SwiftUI
import Theme
import UI

/// Makes cards new again: all, the ones that are often missed, or one part.
struct ResetSheet: View {
    let model: DeckProgressModel

    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var scope = DeckProgressModel.Scope.all
    @State private var counts: [DeckProgressModel.Scope: Int] = [:]
    @State private var keepOrder = true
    @State private var forgetMisses = true

    private var scopes: [DeckProgressModel.Scope] {
        [.all, .missed] + model.parts.map { .part($0.id) }
    }

    private var count: Int { counts[scope] ?? 0 }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        ForEach(scopes, id: \.self) { row($0) }
                    } header: {
                        Text("Which Cards", bundle: .module)
                    } footer: {
                        if model.paused > 0 { Text("Paused cards stay as they are.", bundle: .module) }
                    }
                    Section {
                        Toggle(L("In the order they were made"), isOn: $keepOrder)
                        Toggle(L("Forget how often I missed them"), isOn: $forgetMisses)
                    } header: {
                        Text("Also", bundle: .module)
                    } footer: {
                        Text("The cards are new again, as if you had never seen them, and today's count starts again too. Questions, answers and your charts stay.", bundle: .module)
                    }
                    Section {
                        Button(role: .destructive) {
                            Task {
                                await model.reset(scope, keepOrder: keepOrder, forgetMisses: forgetMisses)
                                dismiss()
                            }
                        } label: {
                            Text("Start \(count) Cards From Zero", bundle: .module)
                                .amgiFont(.bodyEmphasis)
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(count == 0 || model.isWorking)
                        .accessibilityIdentifier("progress.reset.confirm")
                    }
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("Start From Zero"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
            }
            .task {
                if !model.isLoaded { await model.load() }
                for scope in scopes { counts[scope] = await model.count(scope) }
            }
        }
    }

    private func row(_ option: DeckProgressModel.Scope) -> some View {
        Button { scope = option } label: {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: scope == option ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(scope == option ? palette.accent : palette.textTertiary)
                Text(title(option)).foregroundStyle(palette.textPrimary)
                Spacer(minLength: AmgiSpacing.sm)
                if let count = counts[option] {
                    Text(count, format: .number).foregroundStyle(palette.textSecondary)
                }
            }
            .contentShape(.rect)
        }
        .disabled(counts[option] == 0)
        .accessibilityAddTraits(scope == option ? .isSelected : [])
    }

    private func title(_ option: DeckProgressModel.Scope) -> String {
        switch option {
        case .all: L("All cards you have started")
        case .missed: L("Only those I missed \(DeckProgressModel.manyMisses) times or more")
        case .part(let id): L("Only \(model.parts.first { $0.id == id }?.name ?? "")")
        }
    }
}

/// Moves late cards to the next days, so that no day is too full.
struct SpreadSheet: View {
    let model: DeckProgressModel

    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var days = 7
    @State private var late: Int?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        LabeledContent(L("Cards for today and late ones")) {
                            if let late { Text(late, format: .number) } else { ProgressView() }
                        }
                        Stepper(L("Spread over \(days) days"), value: $days, in: 2...30)
                    } footer: {
                        if let late, late > 0 {
                            Text("About \((late + days - 1) / days) cards a day.", bundle: .module)
                        } else if late == 0 {
                            Text("Nothing is late. There is nothing to spread.", bundle: .module)
                        }
                    }
                    Section {
                        Button {
                            Task {
                                await model.spread(over: days)
                                dismiss()
                            }
                        } label: {
                            Text("Spread \(late ?? 0) Cards", bundle: .module)
                                .amgiFont(.bodyEmphasis)
                                .frame(maxWidth: .infinity)
                        }
                        .disabled((late ?? 0) == 0 || model.isWorking)
                    }
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("Spread Over Days"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
            }
            .task { late = await model.countLate() }
        }
    }
}
