//
//  TimingView.swift
//  DecksFeature
//

import AnkiKit
import SwiftUI
import Theme
import UI

/// When the cards of a deck come back: three ways, and only the options that
/// belong to the chosen one.
struct TimingView: View {
    /// The exam of the folder that the deck is in.
    let exam: Date?
    let onExam: (Date) -> Void
    /// `nil` when the deck is not the one of a folder.
    let onLectures: ((ComingLectures) -> Void)?
    private let lectures: ComingLectures?
    private let days: StudyDays

    @Environment(\.palette) private var palette
    @State private var model: TimingModel
    @State private var width: CGFloat = 0
    @State private var showsAllOptions = false
    @State private var saveFailed = false
    @State private var fitFailed = false
    @State private var asksForLectures = false

    init(
        deck: DeckInfo, exam: Date?, lectures: ComingLectures?, days: StudyDays,
        onExam: @escaping (Date) -> Void, onLectures: ((ComingLectures) -> Void)?
    ) {
        self.exam = exam
        self.lectures = lectures
        self.days = days
        self.onExam = onExam
        self.onLectures = onLectures
        _model = State(initialValue: TimingModel(deck: deck, days: days, lectures: lectures))
    }

    private var isWide: Bool { width > 860 }

    var body: some View {
        content
            .background(palette.background)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .safeAreaInset(edge: .bottom, spacing: 0) { if model.hasChanges { saveBar } }
            .animation(AmgiMotion.momentum, value: model.hasChanges)
            .task(id: model.generation) { await model.load() }
            .onDisappear { model.leave() }
            .onChange(of: lectures) { _, new in model.lectures = new }
            .sheet(isPresented: $asksForLectures) {
                ComingLecturesView(deck: model.deck, exam: model.plan.exam ?? exam, lectures: lectures, days: days) { onLectures?($0) }
            }
            .sheet(isPresented: $showsAllOptions) {
                NavigationStack {
                    DeckConfigView(deckId: model.deck.id, deckName: model.deck.name) {
                        showsAllOptions = false
                        model.optionsChanged()
                    }
                }
            }
            .alert(L("Couldn't Save the Times"), isPresented: $saveFailed) {
                Button(L("OK"), role: .cancel) {}
            } message: {
                Text(model.error ?? "")
            }
            .alert(L("No New Times"), isPresented: $fitFailed) {
                Button(L("OK"), role: .cancel) {}
            } message: {
                Text(model.error ?? "")
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoaded {
            HStack(spacing: 0) {
                List {
                    options
                    if !isWide { preview }
                }
                .groupedPage()
                if isWide {
                    List { preview }
                        .groupedPage()
                        .frame(width: 360)
                }
            }
        } else if let error = model.error {
            ContentUnavailableView {
                Label(L("Couldn't Load the Times"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button(L("Try Again")) { Task { await model.load() } }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Options

    @ViewBuilder
    private var options: some View {
        Section { ways }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        Group {
            switch model.plan.kind {
            case .automatic:
                memorySection
                sureSection
            case .goal:
                GoalSection(plan: $model.plan, way: model.goalWay, waiting: model.waiting) { model.startGoal() }
                memorySection
                sureSection
            case .exam:
                ExamSection(
                    plan: $model.plan, way: model.way, lectures: lectures?.left ?? 0,
                    onLectures: onLectures == nil ? nil : { asksForLectures = true }
                )
                memorySection
                sureSection
            case .own:
                OwnTimesSection(plan: $model.plan)
                if !model.plan.staysAtLast {
                    memorySection
                    sureSection
                }
            }
            daySection
            if usesWeek { WeekSection(days: $model.plan.days) }
            scopeSection
            otherSection
            Section {
                Button(L("Show All Options")) { showsAllOptions = true }
                    .disabled(model.hasChanges)
                    .accessibilityIdentifier("timing.allOptions")
            } footer: {
                if model.hasChanges { Text("Save or discard your changes first.", bundle: .module) }
            }
        }
        .groupedRows()
    }

    @ViewBuilder
    private var otherSection: some View {
        let others = model.others
        if !others.isEmpty {
            Section {
                Menu(L("Take the Times From Another Deck")) {
                    ForEach(others) { other in
                        Button { model.take(other) } label: {
                            Text(other.name)
                            Text("\(other.kind.title), \(L("\(other.decks) decks"))", bundle: .module)
                        }
                    }
                }
                .accessibilityIdentifier("timing.others")
            }
        }
    }

    private var ways: some View {
        // Two in a row, or all four, but never three and one.
        let columns = width > 1100 ? 4 : width > 480 ? 2 : 1
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: AmgiSpacing.md), count: columns), spacing: AmgiSpacing.md
        ) {
            ForEach(TimingPlan.Kind.allCases, id: \.self) { kind in
                WayButton(kind: kind, isSelected: model.plan.kind == kind) { model.choose(kind, exam: exam) }
            }
        }
    }

    @ViewBuilder
    private var memorySection: some View {
        if !model.usedMemory {
            Section {
                Toggle(L("Learn from my answers"), isOn: $model.usesMemory)
            } footer: {
                Text("The app looks at your answers to find the best day. This is one switch for all decks.", bundle: .module)
            }
        }
    }

    @ViewBuilder
    private var sureSection: some View {
        if model.usesMemory {
            Section {
                LabeledContent(L("How sure do you want to be?")) {
                    Text("\(model.plan.sureness) of 100 right", bundle: .module).monospacedDigit()
                }
                Slider(value: sureness, in: 70...97, step: 1) {
                    Text("How sure do you want to be?", bundle: .module)
                }
                .accessibilityValue(L("\(model.plan.sureness) of 100 right"))
            } footer: {
                Text("More sure means more repeats every day. 90 is good for most people.", bundle: .module)
            }
            if model.usedMemory { fitSection }
        }
    }

    private var fitSection: some View {
        Section {
            if let remembered = model.remembered {
                LabeledContent(L("You remembered")) { Text("\(remembered) of 100", bundle: .module).monospacedDigit() }
            }
            if let fit = model.fit {
                Label(L("Fitted to \(L("\(fit.answers) answers")). Save to use the new times."), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(palette.positive)
            } else if let note = model.fitNote {
                Label(note, systemImage: "checkmark.circle.fill").foregroundStyle(palette.positive)
            } else {
                Button {
                    Task {
                        await model.fitToAnswers()
                        fitFailed = model.error != nil
                    }
                } label: {
                    HStack {
                        Text("Fit the Times to My Answers", bundle: .module)
                        Spacer(minLength: 0)
                        if model.isFitting { ProgressView() }
                    }
                }
                .disabled(model.isFitting)
                .accessibilityIdentifier("timing.fit")
            }
        } header: {
            Text("My Memory", bundle: .module)
        } footer: {
            Text("The app looks at your answers: easy cards come later, hard cards sooner. Once a month is enough.", bundle: .module)
        }
    }

    private var sureness: Binding<Double> {
        Binding { Double(model.plan.sureness) } set: { model.plan.sureness = Int($0.rounded()) }
    }

    private var daySection: some View {
        Section {
            if !model.plan.kind.hasDays {
                NumberRow(title: L("New cards a day"), value: $model.plan.newPerDay.int32, range: 0...9999)
            }
            NumberRow(title: L("Repeats a day, at most"), value: $model.plan.repeatsPerDay.int32, range: 0...9999)
        }
    }

    /// The engine moves cards between days only when it plans them itself.
    private var usesWeek: Bool {
        model.usesMemory && (model.plan.kind != .own || !model.plan.staysAtLast)
    }

    @ViewBuilder
    private var scopeSection: some View {
        if !model.subdecks.isEmpty {
            Section {
                Picker(L("Use these times for"), selection: $model.includesSubdecks) {
                    Text("This deck only", bundle: .module).tag(false)
                    Text("This deck and \(model.subdecks.count) inside", bundle: .module).tag(true)
                }
                .accessibilityIdentifier("timing.scope")
            } footer: {
                Text("All other decks keep their times.", bundle: .module)
            }
        }
    }

    // MARK: Preview

    @ViewBuilder
    private var preview: some View {
        if model.plan.kind == .own {
            VisitsSection(plan: model.plan).groupedRows()
            ForecastSection(plan: model.plan, waiting: model.waiting, due: model.due).groupedRows()
        } else if model.plan.kind == .exam, let way = model.way, way.daysLeft > 0 {
            WaySection(way: way, waiting: model.waiting, free: model.freeDays).groupedRows()
        } else {
            Section(L("Now")) {
                LabeledContent(L("New cards that wait")) { Text(model.waiting, format: .number) }
                LabeledContent(L("Repeats in the next 7 days")) {
                    Text(model.due.filter { $0.key < 7 }.values.reduce(0, +), format: .number)
                }
            }
            .groupedRows()
        }
    }

    // MARK: Saving

    private var saveBar: some View {
        HStack(spacing: AmgiSpacing.md) {
            Text("Not saved yet", bundle: .module)
                .foregroundStyle(palette.textSecondary)
            Spacer(minLength: 0)
            Button(L("Discard")) { model.discard() }
                .buttonStyle(.bordered)
            Button {
                Task {
                    let date = model.plan.kind == .exam ? model.plan.exam : nil
                    guard await model.save() else {
                        saveFailed = true
                        return
                    }
                    if let date { onExam(date) }
                }
            } label: {
                if model.isSaving { ProgressView() } else { Text("Save", bundle: .module) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isSaving)
            .accessibilityIdentifier("timing.save")
        }
        .buttonBorderShape(.capsule)
        .padding(.horizontal, AmgiSpacing.xl)
        .padding(.vertical, AmgiSpacing.md)
        .background(palette.surfaceElevated)
        .transition(AmgiMotion.slide(from: .bottom))
    }
}

private extension TimingPlan.Kind {
    var title: String {
        switch self {
        case .automatic: L("Automatic")
        case .goal: L("Until a date")
        case .exam: L("Until the exam")
        case .own: L("My own times")
        }
    }
}

private struct WayButton: View {
    let kind: TimingPlan.Kind
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Label(kind.title, systemImage: symbol)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(isSelected ? palette.accent : palette.textPrimary)
                Text(detail)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(AmgiSpacing.lg)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(isSelected ? palette.accentSoft : palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
            .overlay {
                RoundedRectangle(cornerRadius: AmgiRadius.inset)
                    .strokeBorder(isSelected ? palette.accent : palette.border, lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(.rect(cornerRadius: AmgiRadius.inset))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("timing.way.\(kind.rawValue)")
    }

    private var detail: String {
        switch kind {
        case .automatic: L("The app finds the best day for every card.")
        case .goal: L("You choose how many new cards, for example 90 in a month.")
        case .exam: L("You have seen everything before the day you choose.")
        case .own: L("You decide when a card comes back.")
        }
    }

    private var symbol: String {
        switch kind {
        case .automatic: "bolt"
        case .goal: "flag.checkered"
        case .exam: "target"
        case .own: "clock"
        }
    }
}
