//
//  PlanMonth.swift
//  SubjectsFeature
//

import AppCore
import DecksFeature
import SwiftUI
import Theme

/// A month of the plan: how much each day has, and the chosen day beside it.
struct PlanMonth<Detail: View>: View {
    let store: FolderStore
    let numbers: PlanNumbers
    let today: StudyDay
    @Binding var chosen: StudyDay
    let isWide: Bool
    @ViewBuilder let day: (StudyDay) -> Detail

    @Environment(\.palette) private var palette
    @State private var month = StudyDay.today()

    private var plan: StudyPlan { store.plan.plan }

    var body: some View {
        let layout = isWide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: AmgiSpacing.lg))
            : AnyLayout(VStackLayout(spacing: AmgiSpacing.lg))
        layout {
            MonthGrid(month: $month, spacing: AmgiSpacing.xs) { cell($0) }
                .padding(AmgiSpacing.lg)
                .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.card))
            VStack(spacing: AmgiSpacing.lg) {
                day(chosen)
                SeenList(numbers: numbers, store: store, today: today)
            }
            .frame(maxWidth: isWide ? 340 : .infinity)
        }
    }

    private func cell(_ day: StudyDay) -> some View {
        let offset = today.days(to: day), isFree = plan.days.free.contains(day)
        let cards = isFree ? nil : numbers.cards(on: offset), tasks = plan.tasks(on: day)
        let exams = store.subjects.filter { store.settings(of: $0).examDate.map { StudyDay($0) } == day }
        return Button { chosen = day } label: {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                HStack(spacing: AmgiSpacing.xxs) {
                    Text(day.day, format: .number)
                        .amgiFont(.captionBold)
                        .foregroundStyle(day == today ? palette.accent : palette.textPrimary)
                    Spacer(minLength: 0)
                    if !exams.isEmpty {
                        Image(systemName: "graduationcap.fill").foregroundStyle(palette.warning)
                    } else if tasks.contains(where: { $0.done == nil }) {
                        Image(systemName: "circle").foregroundStyle(palette.textSecondary)
                    } else if !tasks.isEmpty {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.positive)
                    }
                }
                .amgiFont(.micro)
                Spacer(minLength: 0)
                if isFree {
                    Text("free", bundle: .module).foregroundStyle(palette.textSecondary)
                } else if let cards, cards > 0 {
                    Text(cards, format: .number).foregroundStyle(palette.accent).monospacedDigit()
                }
            }
            .amgiFont(.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(AmgiSpacing.xs)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .topLeading)
            .background(tile(cards, isFree: isFree), in: .rect(cornerRadius: AmgiRadius.small))
            .overlay {
                if day == chosen {
                    RoundedRectangle(cornerRadius: AmgiRadius.small).strokeBorder(palette.accent, lineWidth: 2)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dropDestination(for: String.self) { ids, _ in
            let moved = plan.tasks.filter { ids.contains($0.id.uuidString) && $0.day != day }
            guard offset >= 0, !moved.isEmpty else { return false }
            store.plan.move(moved, to: day)
            return true
        }
        .accessibilityLabel(day.date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(spoken(cards, isFree: isFree, tasks: tasks.count, exams: exams))
        .accessibilityAddTraits(day == chosen ? .isSelected : [])
    }

    private func tile(_ cards: Int?, isFree: Bool) -> Color {
        isFree || cards == nil || cards == 0 ? palette.surface : palette.accentSoft
    }

    private func spoken(_ cards: Int?, isFree: Bool, tasks: Int, exams: [Subject]) -> String {
        var parts = exams.map { L("Exam: \($0.name)") }
        if isFree { parts.append(L("free")) } else if let cards { parts.append(L("\(cards) cards")) }
        if tasks > 0 { parts.append(L("\(tasks) things to do")) }
        return parts.formatted(.list(type: .and))
    }
}

/// When someone has seen every card of a folder, and whether that is in time.
struct SeenList: View {
    let numbers: PlanNumbers
    let store: FolderStore
    let today: StudyDay

    @Environment(\.palette) private var palette

    var body: some View {
        let rows = numbers.rows.filter { $0.folder != nil }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                Text("All cards seen", bundle: .module)
                    .amgiFont(.cardTitle)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(rows) { line($0) }
            }
            .padding(AmgiSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.card))
        }
    }

    private func line(_ row: PlanNumbers.Row) -> some View {
        let end = row.forecast.lastNewDay.map { today.adding($0) }
        let exam = row.folder.flatMap { store.settings[$0]?.examDate }.map { StudyDay($0) }
        let isLate = if let end, let exam, exam >= today { end >= exam } else { false }
        return HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.sm) {
            Image(systemName: isLate ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isLate ? palette.warning : palette.positive)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(row.name).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
                Text(text(row, end: end, isLate: isLate))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func text(_ row: PlanNumbers.Row, end: StudyDay?, isLate: Bool) -> String {
        guard row.forecast.waiting > 0 else { return L("You have seen all of them.") }
        guard let end else { return L("No new cards come now.") }
        let day = end.date().formatted(.dateTime.day().month(.wide))
        return isLate ? L("On \(day), after the exam. Set its times to “Until the exam”.") : L("On \(day)")
    }
}
