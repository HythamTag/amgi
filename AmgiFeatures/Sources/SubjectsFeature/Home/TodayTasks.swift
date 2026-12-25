//
//  TodayTasks.swift
//  SubjectsFeature
//

import AppCore
import SwiftUI
import Theme

/// On Home: what else there is to do today besides the cards.
struct TodayTasks: View {
    let store: FolderStore
    let onOpen: (PlanTask) -> Void
    let onPlan: () -> Void

    @Environment(\.palette) private var palette
    @State private var changing: PlanTaskDraft?
    @State private var numbers = PlanNumbers()

    var body: some View {
        let today = StudyDay.today(), tasks = store.plan.plan.tasks(on: today)
        let hasLeftOver = !store.plan.plan.leftOver(on: today).isEmpty
        if !tasks.isEmpty || hasLeftOver {
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                HStack {
                    Text("To do today", bundle: .module)
                        .amgiFont(.cardTitle)
                        .foregroundStyle(palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Button(L("See the Week"), action: onPlan)
                        .amgiFont(.bodyEmphasis)
                        .accessibilityIdentifier("home.week")
                }
                LeftOverBanner(plan: store.plan, today: today)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: AmgiSpacing.md)], spacing: AmgiSpacing.md) {
                    ForEach(tasks) { task in
                        PlanTaskRow(task: task, store: store, showsFolder: true, actions: actions)
                            .padding(.horizontal, AmgiSpacing.sm)
                            .padding(.vertical, AmgiSpacing.xs)
                            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
                    }
                }
            }
            .sheet(item: $changing) { TaskSheet(store: store, numbers: numbers, draft: $0) }
        }
    }

    private var actions: PlanActions {
        PlanActions(study: { _ in }, add: { changing = .new(on: $0) }, change: { changing = .change($0) }, open: onOpen)
    }
}
