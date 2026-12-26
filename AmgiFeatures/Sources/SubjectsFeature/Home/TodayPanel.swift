//
//  TodayPanel.swift
//  SubjectsFeature
//

import AnkiKit
import AppCore
import AppShared
import DecksFeature
import SwiftUI
import Theme

/// All that there is to do today in one list: to read, to solve, and the
/// cards.
struct TodayPanel: View {
    let store: FolderStore
    let model: HomeModel
    let onStudy: (DeckID) -> Void
    let onOpen: (PlanTask) -> Void
    let onPlan: () -> Void
    let onRetry: () -> Void

    @Environment(\.palette) private var palette
    @State private var changing: PlanTaskDraft?
    @State private var numbers = PlanNumbers()

    var body: some View {
        let today = StudyDay.today()
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            ShelfTitle(title: L("Today")) {
                Button(L("See the Week"), action: onPlan)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("home.week")
            }
            LeftOverBanner(plan: store.plan, today: today)
            VStack(spacing: 0) {
                ForEach(store.plan.plan.tasks(on: today)) { task in
                    PlanTaskRow(task: task, store: store, showsFolder: true, actions: actions)
                    divider
                }
                cards
                divider
                Button { changing = .new(on: today) } label: {
                    row("plus", palette.accent) {
                        Text("Something to Do…", bundle: .module).foregroundStyle(palette.accent)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.task")
            }
            // The signs stand below the title, not the space around them.
            .padding(.leading, -AmgiSpacing.md)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .sheet(item: $changing) { TaskSheet(store: store, numbers: numbers, draft: $0) }
    }

    private var divider: some View { Divider().padding(.leading, AmgiSpacing.md) }

    /// The symbol stands where the circle of the other things is.
    private func row(_ symbol: String, _ colour: Color, @ViewBuilder words: () -> some View) -> some View {
        HStack(spacing: AmgiSpacing.xs) {
            Image(systemName: symbol)
                .amgiFont(.cardTitle)
                .foregroundStyle(colour)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            words()
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .contentShape(.rect)
    }

    // MARK: Cards

    @ViewBuilder
    private var cards: some View {
        if let message = model.error {
            row("exclamationmark.triangle", palette.warning) {
                lines(L("Couldn't Load Your Cards"), message)
                Spacer(minLength: 0)
                Button(L("Try Again"), action: onRetry).buttonStyle(.bordered)
            }
        } else if !model.hasLoaded {
            row("rectangle.stack", palette.textSecondary) { ProgressView() }
        } else if let next = model.due.first {
            row("rectangle.stack", palette.accent) {
                lines(L("\(model.cards) cards"), detail)
                    .accessibilityIdentifier("home.today")
                Spacer(minLength: 0)
                if model.due.count > 1 { choice }
                Button { onStudy(next.id) } label: {
                    Text("Start", bundle: .module)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, AmgiSpacing.lg)
                        .frame(minHeight: 36)
                        .background(palette.accentSoft, in: .capsule)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressScale)
                .accessibilityLabel(L("Study \(next.name)"))
                .accessibilityIdentifier("home.study")
            }
            .buttonBorderShape(.capsule)
        } else {
            row("checkmark.circle.fill", palette.positive) {
                lines(L("Cards are done"), detail).accessibilityIdentifier("home.today")
            }
        }
    }

    /// The nearest exam comes first; here are all the others.
    private var choice: some View {
        Menu {
            ForEach(model.due) { due in
                Button { onStudy(due.id) } label: { Text(verbatim: "\(due.name)  \(due.cards)") }
            }
        } label: {
            Image(systemName: "chevron.down")
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                .accessibilityLabel(L("Study something else"))
        }
        .accessibilityIdentifier("home.study.menu")
    }

    private func lines(_ title: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
            Text(title)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
            if let detail {
                Text(detail)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String? {
        if store.plan.days.free.contains(.today()) { return L("This is a free day. What is left waits for you.") }
        if model.due.isEmpty { return L("New cards come tomorrow.") }
        return model.minutes.map { L("About \($0) minutes") }
    }

    private var actions: PlanActions {
        PlanActions(study: { _ in }, add: { changing = .new(on: $0) }, change: { changing = .change($0) }, open: onOpen)
    }
}
