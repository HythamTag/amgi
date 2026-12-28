//
//  StatsOverview.swift
//  SubjectsFeature
//

package import AnkiKit
package import DecksFeature
package import SwiftUI
import AppShared
import Theme
import UI

/// How the subjects go, in words first. The charts are one tap away.
package struct StatsOverview<Charts: View>: View {
    private enum Place: Hashable {
        case charts
        case deck(DeckInfo, name: String, DeckPart)
    }

    private struct LoadKey: Equatable {
        let generation: Int
        let folders: [Subject]
        let settings: [Subject.ID: SubjectSettings]
        let days: StudyDays
    }

    private struct OpenDay: Identifiable { let id: Int }

    private let store: FolderStore
    private let actions: LibraryActions
    private let charts: () -> Charts

    @State private var model = StatsModel()
    @State private var day: OpenDay?
    @State private var afterSheet: (() -> Void)?
    @State private var isStarting = false
    @Environment(\.palette) private var palette

    package init(store: FolderStore, actions: LibraryActions, @ViewBuilder charts: @escaping () -> Charts) {
        self.store = store
        self.actions = actions
        self.charts = charts
    }

    package var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                if model.isLoaded { content } else { ProgressView().frame(maxWidth: .infinity).padding(.top, AmgiSpacing.xxl) }
            }
            .padding(AmgiSpacing.lg)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .background(palette.background)
        .navigationTitle(L("Stats"))
        .task(id: LoadKey(generation: model.generation, folders: store.active, settings: store.settings, days: store.plan.days)) {
            await load()
        }
        .refreshable { await load() }
        .navigationDestination(for: Place.self) { place in
            switch place {
            case .charts: charts().sideMenuButton()
            case .deck(let deck, let name, let part):
                DeckPartView(deck: deck, title: name, part: part).environment(\.libraryActions, actions).sideMenuButton()
            }
        }
        .sheet(item: $day, onDismiss: runAfterSheet) { day in
            StudyDaySheet(day: day.id, record: model.record, rows: model.rows) { cards in
                afterSheet = { start { try await model.round(cards) } }
            }
        }
        .subjectError($model.error)
    }

    private func load() async {
        await model.load(folders: store.active, settings: store.settings, days: store.plan.days)
    }

    private func runAfterSheet() {
        afterSheet?()
        afterSheet = nil
    }

    private func start(_ round: @escaping () async throws -> DeckID?) {
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                if let deck = try await round() { actions.study(deck) }
            } catch {
                model.error = error.localizedDescription
            }
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if model.rows.isEmpty, model.record.answers.isEmpty {
            ContentUnavailableView {
                Label(L("Nothing to Count Yet"), systemImage: "chart.bar")
            } description: {
                Text("After your first cards you see here how each subject goes.", bundle: .module)
            }
        } else {
            LazyVGrid(columns: columns(280), alignment: .leading, spacing: AmgiSpacing.lg) {
                ForEach(model.rows) { SubjectStats(row: $0, onOpen: place(.progress, of: $0), onPlan: place(.timing, of: $0)) }
            }
            LazyVGrid(columns: columns(360), alignment: .leading, spacing: AmgiSpacing.lg) {
                StatsCard(title: L("Study Days"), detail: streak) {
                    StudyDayGrid(record: model.record) { day = OpenDay(id: $0) }
                }
                if model.coming.hasLoaded { ComingCards(numbers: model.coming) }
                if !model.weak.isEmpty { weakParts }
                month
            }
            NavigationLink(value: Place.charts) { Label(L("All Charts"), systemImage: "chart.xyaxis.line") }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .accessibilityIdentifier("stats.charts")
        }
    }

    private func place(_ part: DeckPart, of row: StatsModel.Row) -> Place { .deck(row.deck, name: row.subject.name, part) }

    private func columns(_ least: CGFloat) -> [GridItem] {
        [GridItem(.adaptive(minimum: least), spacing: AmgiSpacing.lg, alignment: .top)]
    }

    private var streak: String? {
        let days = model.record.streak
        return days == 0 ? nil : L("\(days) days in a row")
    }

    private var weakParts: some View {
        StatsCard(title: L("Where I Forget the Most"), detail: L("last 30 days")) {
            VStack(spacing: AmgiSpacing.xs) {
                ForEach(model.weak) { part in
                    HStack(spacing: AmgiSpacing.md) {
                        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                            HStack {
                                Text(part.name).foregroundStyle(palette.textPrimary).lineLimit(1)
                                Spacer(minLength: AmgiSpacing.sm)
                                Text("\(part.right) % right", bundle: .module)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textSecondary)
                            }
                            ProgressView(value: Double(part.right) / 100)
                                .tint(part.right < 60 ? palette.danger : palette.warning)
                                .accessibilityHidden(true)
                        }
                        .accessibilityElement(children: .combine)
                        Button(L("Study")) { start { await model.study(part) } }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .disabled(isStarting)
                            .accessibilityLabel(L("Study \(part.name)"))
                            .accessibilityIdentifier("stats.study")
                    }
                    .frame(minHeight: 44)
                }
            }
            .amgiFont(.body)
        }
    }

    private var month: some View {
        let days = -29...0
        return StatsCard(title: L("Last 30 Days")) {
            VStack(spacing: AmgiSpacing.md) {
                LabeledContent(L("Answers")) { Text(model.record.answers(in: days), format: .number) }
                LabeledContent(L("Right")) { Text(model.right.map { "\($0) %" } ?? "–") }
                LabeledContent(L("Time")) { Text(StudyTime.text(minutes: model.record.minutes(in: days))) }
            }
            .amgiFont(.body)
            .monospacedDigit()
        }
    }
}

enum StudyTime {
    static func text(minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

/// A white box with a title.
struct StatsCard<Content: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let content: Content

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .amgiFont(.cardTitle)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: AmgiSpacing.sm)
                if let detail {
                    Text(detail)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            content
        }
        .padding(AmgiSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.card))
    }
}

/// One subject: how far it is, and if that is enough for the exam.
private struct SubjectStats<Place: Hashable>: View {
    let row: StatsModel.Row
    let onOpen: Place
    let onPlan: Place

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            NavigationLink(value: onOpen) {
                VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.subject.name)
                            .amgiFont(.cardTitle)
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: AmgiSpacing.sm)
                        state.fixedSize()
                    }
                    CardProgressBar(progress: row.progress)
                    Text(text)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("stats.subject.\(row.subject.name)")
            if left != nil || row.goal != nil {
                NavigationLink(row.outlook == nil && row.goal == nil ? L("Make a Plan") : L("See the Plan"), value: onPlan)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .accessibilityIdentifier("stats.plan.\(row.subject.name)")
            }
        }
        .padding(AmgiSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.card))
    }

    /// Days until the exam, while it is not over.
    private var left: Int? {
        row.exam.map { HomeNumbers.days(until: $0) }.flatMap { $0 < 0 ? nil : $0 }
    }

    @ViewBuilder
    private var state: some View {
        if let isLate = row.goal?.isLate ?? (left == nil ? nil : row.outlook?.isLate) {
            Label(isLate ? L("Tight") : L("On Plan"), systemImage: isLate ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .amgiFont(.captionBold)
                .foregroundStyle(isLate ? palette.warning : palette.positive)
        }
    }

    private var text: String {
        if let goal = row.goal {
            return [left.flatMap { _ in row.exam }.flatMap { ExamText.short($0) }.map { $0 + ". " }, OutlookText.text(goal) + "."].compactMap(\.self).joined()
        }
        guard left != nil, let exam = row.exam.flatMap({ ExamText.short($0) }) else {
            return row.progress.total == 0 ? L("No cards yet") : L("\(row.progress.known) known, \(row.progress.learning) learning, \(row.progress.total) in all")
        }
        guard let outlook = row.outlook else { return L("\(exam). The cards have no plan for it yet.") }
        return exam + ". " + OutlookText.text(outlook, lectures: row.lectures)
    }
}

/// The cards of the next two weeks.
private struct ComingCards: View {
    let numbers: PlanNumbers

    private static let days = 14

    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .body) private var height = 110.0

    private struct Day: Identifiable {
        let id: Int
        let cards: Int
        var date: Date { Calendar.current.date(byAdding: .day, value: id, to: .now) ?? .now }
    }

    var body: some View {
        let days = (1...Self.days).map { Day(id: $0, cards: numbers.cards(on: $0) ?? 0) }
        let most = days.max { $0.cards < $1.cards }
        StatsCard(title: L("What Comes"), detail: L("next 14 days")) {
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                HStack(alignment: .bottom, spacing: AmgiSpacing.xs) {
                    ForEach(days) { day in
                        VStack(spacing: AmgiSpacing.xs) {
                            RoundedRectangle(cornerRadius: AmgiRadius.small)
                                .fill(day.id == most?.id ? palette.warning : palette.accent)
                                .frame(height: max(4, height * Double(day.cards) / Double(max(most?.cards ?? 0, 1))))
                            Text(day.date, format: .dateTime.day())
                                .amgiFont(.micro)
                                .foregroundStyle(palette.textTertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement()
                        .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .accessibilityValue(L("\(day.cards) cards"))
                    }
                }
                if let most, most.cards > 0 {
                    Text("The fullest day is \(most.date.formatted(.dateTime.weekday(.wide).day().month(.wide))), with \(L("\(most.cards) cards")).", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                } else {
                    Text("No cards are planned.", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
    }
}
