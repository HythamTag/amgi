//
//  TodayPanel.swift
//  SubjectsFeature
//

import AnkiKit
import AppCore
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
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            HStack {
                Text("Today", bundle: .module)
                    .amgiFont(.cardTitle)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(L("See the Week"), action: onPlan)
                    .amgiFont(.bodyEmphasis)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("home.week")
            }
            .padding(.horizontal, AmgiSpacing.sm)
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
            Spacer(minLength: 0)
        }
        .padding(AmgiSpacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.hero))
        .sheet(item: $changing) { TaskSheet(store: store, numbers: numbers, draft: $0) }
    }

    private var divider: some View { Divider().padding(.leading, 44 + AmgiSpacing.xs) }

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
        .frame(maxWidth: .infinity, alignment: .leading)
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
                lines(L("Study \(model.cards) cards"), detail)
                    .accessibilityIdentifier("home.today")
                Spacer(minLength: 0)
                if model.due.count > 1 { choice }
                Button(L("Start")) { onStudy(next.id) }
                    .buttonStyle(.amgiProminent)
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
