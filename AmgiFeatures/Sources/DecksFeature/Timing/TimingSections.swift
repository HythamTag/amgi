//
//  TimingSections.swift
//  DecksFeature
//

import AppCore
import Charts
package import SwiftUI
import Theme
import UI

extension TimeStep {
    var text: String {
        switch unit {
        case .minutes: L("\(amount) min")
        case .hours: L("\(amount) h")
        case .days: L("\(amount) days")
        }
    }
}

/// The times as a row of buttons; the chosen one is changed below.
struct OwnTimesSection: View {
    @Binding var plan: TimingPlan

    @Environment(\.palette) private var palette
    @State private var selected: Int?

    var body: some View {
        Section {
            ScrollView(.horizontal) {
                HStack(spacing: AmgiSpacing.sm) {
                    ForEach(Array(plan.times.enumerated()), id: \.offset) { index, time in
                        Button { selected = selected == index ? nil : index } label: {
                            Text(time.text)
                                .amgiFont(.bodyEmphasis)
                                .foregroundStyle(selected == index ? palette.onAccent : palette.accent)
                                .padding(.horizontal, AmgiSpacing.md)
                                .frame(minHeight: 44)
                                .background(selected == index ? palette.accentFill : palette.accentSoft, in: .rect(cornerRadius: AmgiRadius.control))
                        }
                        .accessibilityLabel(L("Time \(index + 1): \(time.text)"))
                        .accessibilityAddTraits(selected == index ? .isSelected : [])
                    }
                    Button(action: add) {
                        Image(systemName: "plus")
                            .frame(minWidth: 44, minHeight: 44)
                            .background(palette.surface, in: .rect(cornerRadius: AmgiRadius.control))
                    }
                    .accessibilityLabel(L("Add a Time"))
                    .accessibilityIdentifier("timing.add")
                }
                .buttonStyle(.plain)
            }
            .scrollIndicators(.hidden)
            if let selected, plan.times.indices.contains(selected) { editor(selected) }
        } header: {
            Text("After a right answer, ask me again in", bundle: .module)
        } footer: {
            Text("Good goes to the next time. Hard repeats the same time. Easy jumps past the last one.", bundle: .module)
        }
        Section {
            Picker(L("After the last time"), selection: $plan.staysAtLast) {
                Text("Stay at \(plan.times.last?.text ?? "")", bundle: .module).tag(true)
                Text("The app plans on", bundle: .module).tag(false)
            }
            Picker(L("If I miss a card later"), selection: $plan.miss) {
                Text("Start again", bundle: .module).tag(TimingPlan.Miss.startOver)
                Text("10 min, then 1 day", bundle: .module).tag(TimingPlan.Miss.shortRepeat)
            }
        } footer: {
            Text("A card you miss before the last time always starts again.", bundle: .module)
        }
    }

    private func editor(_ index: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AmgiSpacing.lg) {
                amount(index).fixedSize()
                unit(index).fixedSize()
                Spacer(minLength: 0)
                remove(index)
            }
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                amount(index)
                unit(index)
                remove(index)
            }
        }
        .buttonStyle(.borderless)
    }

    private func amount(_ index: Int) -> some View {
        Stepper(value: $plan.times[index].amount, in: TimeStep.amounts) {
            Text(plan.times[index].text).monospacedDigit().frame(minWidth: 72, alignment: .leading)
        }
    }

    private func unit(_ index: Int) -> some View {
        Picker(L("Unit"), selection: $plan.times[index].unit) {
            Text("minutes", bundle: .module).tag(TimeStep.Unit.minutes)
            Text("hours", bundle: .module).tag(TimeStep.Unit.hours)
            Text("days", bundle: .module).tag(TimeStep.Unit.days)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private func remove(_ index: Int) -> some View {
        Button(L("Remove"), role: .destructive) {
            selected = nil
            plan.times.remove(at: index)
        }
        .disabled(plan.times.count == 1)
    }

    /// Twice the last time is a good next one.
    private func add() {
        guard let last = plan.times.last else { return }
        let next = TimeStep(minutes: last.minutes * 2)
        plan.times.append(last.unit == .days ? next : next.days > 0 ? TimeStep(1, .days) : next)
        selected = plan.times.count - 1
    }
}

/// How many new cards until which day.
struct GoalSection: View {
    @Binding var plan: TimingPlan
    let way: StudyGoal.Way?
    let waiting: Int
    let onNext: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        if let goal = plan.goal, let way {
            Section {
                NumberRow(title: L("New cards"), value: cards(goal), range: 1...9999)
                    .accessibilityIdentifier("goal.cards")
                DatePicker(L("Until"), selection: day(goal), in: Date.now..., displayedComponents: .date)
                    .accessibilityIdentifier("goal.day")
                if way.done > 0 {
                    ProgressView(value: Double(way.done), total: Double(max(goal.cards, 1))) {
                        Text("\(way.done) of \(goal.cards) started", bundle: .module).monospacedDigit()
                    }
                    .tint(palette.positive)
                }
                result(way)
                if way.isReached || way.isLate {
                    Button(L("Set the Next Goal"), action: onNext).accessibilityIdentifier("goal.next")
                }
            } footer: {
                Text("The app divides them over the days. When you miss a day, the rest is divided again. Cards that you add later don't change the goal. Repeats come on top.", bundle: .module)
            }
        }
    }

    private func cards(_ goal: StudyGoal) -> Binding<Int32> {
        Binding { Int32(clamping: goal.cards) } set: { plan.goal?.cards = Int($0) }
    }

    private func day(_ goal: StudyGoal) -> Binding<Date> {
        Binding { max(goal.day, .now) } set: { plan.goal?.day = $0 }
    }

    @ViewBuilder
    private func result(_ way: StudyGoal.Way) -> some View {
        if way.isReached {
            Label(
                way.done > 0 ? L("You reached your goal. Only repeats come now.") : L("There are no new cards in this deck."),
                systemImage: way.done > 0 ? "checkmark.circle.fill" : "info.circle"
            )
            .foregroundStyle(way.done > 0 ? palette.positive : palette.textSecondary)
        } else if way.isLate {
            Label(L("The day has passed, and \(L("\(way.left) cards")) are left. They go on with \(way.newPerDay) a day."), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(palette.warning)
        } else {
            LabeledContent(L("New cards a day")) { Text(way.newPerDay, format: .number).monospacedDigit() }
            LabeledContent(L("The last one comes")) { Text(date(way.lastNewDay), format: .dateTime.day().month(.wide)) }
            if let goal = plan.goal, waiting + way.done < goal.cards {
                Text("Only \(L("\(waiting) cards")) are new in this deck.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private func date(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: .now) ?? .now }
}

struct ExamSection: View {
    @Binding var plan: TimingPlan
    let way: TimingForecast.Way?
    /// How many are still to come.
    let lectures: Int
    let onLectures: (() -> Void)?

    @Environment(\.palette) private var palette

    var body: some View {
        Section {
            DatePicker(
                L("The exam is on"),
                selection: Binding { plan.exam ?? .now } set: { plan.exam = $0 },
                in: Date.now...
            )
            Picker(L("Finish all new cards"), selection: $plan.quietDays) {
                Text("1 day before", bundle: .module).tag(1)
                Text("1 week before", bundle: .module).tag(7)
                Text("2 weeks before", bundle: .module).tag(14)
            }
            if let onLectures {
                Button(action: onLectures) {
                    LabeledContent(L("Lectures still to come")) {
                        Text(lectures == 0 ? L("None") : L("\(lectures) more")).foregroundStyle(palette.accent)
                    }
                    .foregroundStyle(palette.textPrimary)
                }
                .accessibilityIdentifier("timing.lectures")
            }
            if let way { WayResult(way: way, lectures: lectures) }
        } footer: {
            Text("The number of new cards is worked out again every day. If you miss a day, the rest is spread over the days that are left.", bundle: .module)
        }
    }
}

/// Seven buttons; each tap goes from full to half to a little.
package struct WeekSection: View {
    @Binding private var days: [DayLoad]

    @Environment(\.palette) private var palette

    package init(days: Binding<[DayLoad]>) { _days = days }

    package var body: some View {
        Section {
            HStack(spacing: AmgiSpacing.xs) {
                ForEach(days.indices, id: \.self) { index in
                    dayButton(index)
                }
            }
            .buttonStyle(.plain)
        } header: {
            Text("My Days", bundle: .module)
        } footer: {
            Text("Tap a day to give it fewer repeats.", bundle: .module)
        }
    }

    private func dayButton(_ index: Int) -> some View {
        let load = days[index], name = EasyDaysSection.weekdayLabel(index)
        return Button { days[index] = load.next } label: {
            VStack(spacing: AmgiSpacing.xxs) {
                Text(String(name.prefix(3))).amgiFont(.captionBold)
                Text(load.text).amgiFont(.micro)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(textColor(load))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(tileColor(load), in: .rect(cornerRadius: AmgiRadius.small))
        }
        .accessibilityLabel(name)
        .accessibilityValue(load.text)
        .accessibilityHint(L("Changes how many cards this day gets"))
    }

    private func textColor(_ load: DayLoad) -> Color {
        switch load {
        case .full: palette.onAccent
        case .half: palette.accent
        case .little: palette.textSecondary
        }
    }

    private func tileColor(_ load: DayLoad) -> Color {
        switch load {
        case .full: palette.accentFill
        case .half: palette.accentSoft
        case .little: palette.surface
        }
    }
}

private extension DayLoad {
    var next: Self { Self(rawValue: rawValue + 1) ?? .full }

    var text: String {
        switch self {
        case .full: L("full")
        case .half: L("half")
        case .little: L("a little")
        }
    }
}

// MARK: - Preview of my own times

struct VisitsSection: View {
    let plan: TimingPlan

    @Environment(\.palette) private var palette

    var body: some View {
        Section(L("One card, always right")) {
            ForEach(Array(TimingForecast.visits(plan.times).enumerated()), id: \.offset) { _, visit in
                LabeledContent {
                    Text(visit.after.map { L("after \($0.text)") } ?? L("first time"))
                        .foregroundStyle(palette.textSecondary)
                } label: {
                    Text(day(visit.day))
                }
            }
        }
    }

    private func day(_ offset: Int) -> String {
        guard offset > 0, let date = Calendar.current.date(byAdding: .day, value: offset, to: .now) else { return L("Today") }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.wide))
    }
}

struct ForecastSection: View {
    let plan: TimingPlan
    let waiting: Int
    let due: [Int: Int]

    @Environment(\.palette) private var palette

    var body: some View {
        let days = TimingForecast.cardsPerDay(plan, waiting: waiting, due: due)
        Section {
            Chart(Array(days.enumerated()), id: \.offset) { offset, cards in
                BarMark(x: .value(L("Day"), offset), y: .value(L("Cards"), cards))
                    .foregroundStyle(palette.accent)
            }
            .chartXAxis {
                AxisMarks(values: [0, 7, 14, 21]) { mark in
                    AxisValueLabel {
                        if let offset = mark.as(Int.self) { Text(date(offset)) }
                    }
                }
            }
            .frame(height: 140)
            .accessibilityLabel(L("Cards on each of the next \(days.count) days"))
            if let most = days.max(), let day = days.firstIndex(of: most), most > 0 {
                Text("Busiest day: \(date(day)), \(L("\(most) cards"))", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        } header: {
            Text("Cards a Day", bundle: .module)
        } footer: {
            Text("If every answer is right. Cards you miss come on top.", bundle: .module)
        }
    }

    private func date(_ offset: Int) -> String {
        (Calendar.current.date(byAdding: .day, value: offset, to: .now) ?? .now).formatted(.dateTime.day().month(.abbreviated))
    }
}

/// The new cards of each day up to the exam, and the room for lectures.
struct WaySection: View {
    let way: TimingForecast.Way
    let waiting: Int
    let free: Set<Int>

    @Environment(\.palette) private var palette

    private struct Bar: Identifiable {
        let id: Int
        let cards: TimingForecast.NewCards
    }

    private var bars: [Bar] {
        TimingForecast.newCards(perDay: way.newPerDay, waiting: waiting, lectures: way.lectures, days: way.daysLeft, free: free)
            .enumerated().map { Bar(id: $0.offset, cards: $0.element) }
    }

    var body: some View {
        let known = L("Cards that are here"), kept = L("Kept free for new lectures")
        Section {
            Chart(bars) { bar in
                BarMark(x: .value(L("Day"), bar.id), y: .value(L("Cards"), bar.cards.known))
                    .foregroundStyle(by: .value(L("Kind"), known))
                BarMark(x: .value(L("Day"), bar.id), y: .value(L("Cards"), bar.cards.kept))
                    .foregroundStyle(by: .value(L("Kind"), kept))
            }
            .chartForegroundStyleScale([known: palette.accent, kept: palette.accentSoft])
            .chartLegend(way.lectures.coming.isEmpty ? .hidden : .visible)
            .chartXAxis {
                AxisMarks(values: [0, way.daysLeft / 2, way.daysLeft]) { mark in
                    AxisValueLabel {
                        if let offset = mark.as(Int.self) { Text(offset == way.daysLeft ? L("Exam") : date(offset)) }
                    }
                }
            }
            .chartXScale(domain: 0...way.daysLeft)
            .frame(height: 160)
            .accessibilityLabel(L("New cards on each day until the exam"))
        } header: {
            Text("Your Way to the Exam", bundle: .module)
        } footer: {
            Text("New cards a day. Repeats come on top.", bundle: .module)
        }
    }

    private func date(_ offset: Int) -> String {
        (Calendar.current.date(byAdding: .day, value: offset, to: .now) ?? .now).formatted(.dateTime.day().month(.abbreviated))
    }
}
