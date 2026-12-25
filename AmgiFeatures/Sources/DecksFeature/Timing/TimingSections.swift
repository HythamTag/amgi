//
//  TimingSections.swift
//  DecksFeature
//

import AppCore
import Charts
import SwiftUI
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
                                .background(selected == index ? palette.accent : palette.accentSoft, in: .rect(cornerRadius: AmgiRadius.control))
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

struct ExamSection: View {
    @Binding var plan: TimingPlan
    let way: TimingForecast.Way?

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
            if let way { result(way) }
        } footer: {
            Text("The number of new cards is worked out again every day. If you miss a day, the rest is spread over the days that are left.", bundle: .module)
        }
    }

    @ViewBuilder
    private func result(_ way: TimingForecast.Way) -> some View {
        let new = L("\(way.newPerDay) new cards a day")
        if way.newPerDay == 0 {
            Label(L("You have seen all cards. Only repeats are left."), systemImage: "checkmark.circle.fill")
                .foregroundStyle(palette.positive)
        } else if way.isLate {
            Label(L("\(new), up to the exam. There is no quiet time left."), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(palette.warning)
        } else {
            Label(L("\(new). You will have seen all of them by \(day(way.lastNewDay))."), systemImage: "checkmark.circle.fill")
                .foregroundStyle(palette.positive)
        }
    }

    private func day(_ offset: Int) -> String {
        (Calendar.current.date(byAdding: .day, value: offset, to: .now) ?? .now).formatted(.dateTime.day().month(.wide))
    }
}

/// Seven buttons; each tap goes from full to half to a little.
struct WeekSection: View {
    @Binding var days: [TimingPlan.DayLoad]

    @Environment(\.palette) private var palette

    var body: some View {
        Section {
            HStack(spacing: AmgiSpacing.xs) {
                ForEach(days.indices, id: \.self) { index in
                    Button { days[index] = days[index].next } label: {
                        VStack(spacing: AmgiSpacing.xxs) {
                            Text(EasyDaysSection.weekdayLabel(index).prefix(3))
                                .amgiFont(.captionBold)
                            Text(days[index].text).amgiFont(.micro)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(foreground(days[index]))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(background(days[index]), in: .rect(cornerRadius: AmgiRadius.small))
                    }
                    .accessibilityLabel(EasyDaysSection.weekdayLabel(index))
                    .accessibilityValue(days[index].text)
                    .accessibilityHint(L("Changes how many cards this day gets"))
                }
            }
            .buttonStyle(.plain)
        } header: {
            Text("My Days", bundle: .module)
        } footer: {
            Text("Tap a day to give it fewer repeats.", bundle: .module)
        }
    }

    private func foreground(_ load: TimingPlan.DayLoad) -> Color {
        switch load {
        case .full: palette.onAccent
        case .half: palette.accent
        case .little: palette.textSecondary
        }
    }

    private func background(_ load: TimingPlan.DayLoad) -> Color {
        switch load {
        case .full: palette.accent
        case .half: palette.accentSoft
        case .little: palette.surface
        }
    }
}

private extension TimingPlan.DayLoad {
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
