//
//  StudyDayGrid.swift
//  SubjectsFeature
//

import AppCore
import SwiftUI
import Theme

/// A square for each day, as many weeks as fit. A tap opens the day.
struct StudyDayGrid: View {
    let record: StudyRecord
    let onOpen: (Int) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.calendar) private var calendar
    @State private var width: CGFloat = 0

    private static let square = 18.0
    private static let gap = 4.0
    private static let step = square + gap

    private var grid: StudyDayGridDays {
        StudyDayGridDays(
            weeks: min(52, max(1, Int((width + Self.gap) / Self.step))),
            weekday: calendar.component(.weekday, from: .now), firstWeekday: calendar.firstWeekday
        )
    }

    var body: some View {
        let grid = grid
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Canvas { context, _ in
                for week in 0..<grid.weeks {
                    for row in 0..<7 {
                        guard let day = grid.day(week: week, row: row) else { continue }
                        let place = CGRect(
                            x: Double(week) * Self.step, y: Double(row) * Self.step, width: Self.square, height: Self.square
                        )
                        context.fill(Path(roundedRect: place, cornerRadius: AmgiRadius.small), with: .color(color(record.level(on: day))))
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 7 * Self.step, maxHeight: 7 * Self.step)
            .contentShape(.rect)
            .onTapGesture(coordinateSpace: .local) { place in
                let day = grid.day(week: Int(place.x / Self.step), row: Int(place.y / Self.step))
                // A tap beside a small square still finds a day with answers.
                if let day { onOpen(record.answers[day] == nil ? nearest(to: day) ?? day : day) }
            }
            HStack {
                Text(date(of: grid.day(week: 0, row: 0) ?? 0), format: .dateTime.month(.wide))
                Spacer()
                Text("now", bundle: .module)
            }
            .amgiFont(.micro)
            .foregroundStyle(palette.textTertiary)
            .accessibilityHidden(true)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(L("Study Days"))
        .accessibilityValue(L("\(record.streak) days in a row"))
        .accessibilityAction { onOpen(record.neighbour(of: 1, step: -1) ?? 0) }
        .accessibilityIdentifier("stats.days")
    }

    /// Only a day right beside it: the finger did not mean another week.
    private func nearest(to day: Int) -> Int? {
        [day - 1, day + 1].first { record.answers[$0] != nil }
    }

    private func date(of day: Int) -> Date { StudyDay.today().adding(day).date() }

    private func color(_ level: Int) -> Color {
        level == 0 ? palette.border.opacity(0.6) : palette.accent.opacity([0.25, 0.5, 0.75, 1][min(level, 4) - 1])
    }
}
