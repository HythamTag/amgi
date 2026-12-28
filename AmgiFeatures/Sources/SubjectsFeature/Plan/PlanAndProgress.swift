//
//  PlanAndProgress.swift
//  SubjectsFeature
//

import AppShared
package import DecksFeature
package import SwiftUI
import Theme

/// What comes next and how it went so far, side by side: both answer whether
/// someone will be ready in time.
package struct PlanAndProgress<Charts: View>: View {
    private enum Part: CaseIterable {
        case plan, progress

        var title: String {
            switch self {
            case .plan: L("Plan")
            case .progress: L("Progress")
            }
        }
    }

    private let store: FolderStore
    private let actions: LibraryActions
    private let charts: () -> Charts

    @State private var part = Part.plan

    package init(store: FolderStore, actions: LibraryActions, @ViewBuilder charts: @escaping () -> Charts) {
        self.store = store
        self.actions = actions
        self.charts = charts
    }

    package var body: some View {
        page.partPicker($part, options: Part.allCases, title: \.title)
    }

    @ViewBuilder
    private var page: some View {
        switch part {
        case .plan: PlanView(store: store, onStudy: actions.study)
        case .progress: StatsOverview(store: store, actions: actions, charts: charts)
        }
    }
}
