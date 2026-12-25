//
//  MonthGrid.swift
//  SubjectsFeature
//

import AppCore
import SwiftUI
import Theme

/// A month as on paper. What a day looks like is up to the screen.
struct MonthGrid<Cell: View>: View {
    /// Any day of the month.
    @Binding var month: StudyDay
    let spacing: CGFloat
    @ViewBuilder let cell: (StudyDay) -> Cell

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: AmgiSpacing.sm) {
            HStack(spacing: 0) {
                Text(month.date().formatted(.dateTime.month(.wide).year()))
                    .amgiFont(.cardTitle)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                turn(-1, "chevron.left", L("Month before"))
                turn(1, "chevron.right", L("Next month"))
            }
            Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
                GridRow {
                    ForEach(CalendarMonth.weekdays, id: \.self) { index in
                        Text(CalendarMonth.weekdayName(index))
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                    }
                }
                ForEach(Array(CalendarMonth.weeks(of: month).enumerated()), id: \.offset) { _, week in
                    GridRow {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, day in place(day) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func place(_ day: StudyDay?) -> some View {
        if let day {
            cell(day)
        } else {
            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
        }
    }

    private func turn(_ step: Int, _ symbol: String, _ label: String) -> some View {
        Button { month = CalendarMonth.first(of: month, plus: step) } label: {
            Image(systemName: symbol)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.accent)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The weeks of a month. No views, so that every one can be tested.
enum CalendarMonth {
    /// 0 is Monday. The week begins as in the settings of the device.
    static func weekdays(firstWeekday: Int) -> [Int] { (0..<7).map { ($0 + firstWeekday + 5) % 7 } }
    static var weekdays: [Int] { weekdays(firstWeekday: Calendar.current.firstWeekday) }

    static func weekdayName(_ index: Int, calendar: Calendar = .current) -> String {
        calendar.shortWeekdaySymbols[(index + 1) % 7]
    }

    static func first(of day: StudyDay, plus months: Int = 0) -> StudyDay {
        // 45 days after the first is always in the next month, and 10 days
        // before it always in the last one.
        (0..<abs(months)).reduce(day.adding(1 - day.day)) { start, _ in
            let near = start.adding(months > 0 ? 45 : -10)
            return near.adding(1 - near.day)
        }
    }

    /// `nil` for the days of the months around it.
    static func weeks(of day: StudyDay, firstWeekday: Int = Calendar.current.firstWeekday) -> [[StudyDay?]] {
        let start = first(of: day), next = first(of: day, plus: 1)
        let before = weekdays(firstWeekday: firstWeekday).firstIndex(of: start.weekday()) ?? 0
        var days: [StudyDay?] = Array(repeating: nil, count: before)
        days += (0..<start.days(to: next)).map { start.adding($0) }
        while days.count % 7 != 0 { days.append(nil) }
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<$0 + 7]) }
    }
}
