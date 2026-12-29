//
//  PlanDayRow.swift
//  SubjectsFeature
//

import AnkiKit
import AppCore
import AppShared
import DecksFeature
import SwiftUI
import Theme

/// One day: its cards, what else there is to do, and how long all of it takes.
struct PlanDayRow: View {
    let day: StudyDay
    /// Counted from today; a day of the past is below zero.
    let offset: Int
    let isWide: Bool
    let store: FolderStore
    let numbers: PlanNumbers
    let actions: PlanActions

    @Environment(\.palette) private var palette
    @State private var isTarget = false
    @State private var showsCards = false

    private var plan: PlanStore { store.plan }
    private var tasks: [PlanTask] { plan.plan.tasks(on: day) }
    private var isFree: Bool { plan.days.free.contains(day) }
    private var exams: [Subject] { store.exams(on: day) }

    var body: some View {
        Group {
            if isWide {
                HStack(alignment: .top, spacing: AmgiSpacing.lg) {
                    date.frame(width: 120, alignment: .leading)
                    cards.frame(width: 124, alignment: .leading)
                    list
                    time.padding(.top, AmgiSpacing.md)
                    add
                }
            } else {
                VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                    HStack(alignment: .top, spacing: AmgiSpacing.sm) {
                        date.layoutPriority(-1)
                        Spacer(minLength: 0)
                        cards.fixedSize(horizontal: true, vertical: false)
                        add
                    }
                    if !tasks.isEmpty || !exams.isEmpty || isFree { list }
                }
            }
        }
        .padding(.vertical, AmgiSpacing.md)
        .background(isTarget ? palette.accentSoft : .clear, in: .rect(cornerRadius: AmgiRadius.inset))
        .dropDestination(for: String.self) { ids, _ in
            let moved = plan.plan.tasks.filter { ids.contains($0.id.uuidString) && $0.day != day }
            guard offset >= 0, !moved.isEmpty else { return false }
            plan.move(moved, to: day)
            return true
        } isTargeted: { isTarget = $0 && offset >= 0 }
        .contextMenu {
            if offset >= 0 {
                Button(isFree ? L("Learn on This Day") : L("Make It a Free Day"), systemImage: isFree ? "book" : "sun.max") {
                    plan.setFree(!isFree, day)
                }
                Button(L("Add Something to Do…"), systemImage: "plus") { actions.add(day) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan.day.\(offset)")
    }

    private var date: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
            Text(offset == 0 ? L("Today") : day.date().formatted(.dateTime.weekday(.wide)))
                .amgiFont(.cardTitle)
                .foregroundStyle(offset == 0 ? palette.accent : palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var subtitle: String {
        let date = day.date().formatted(.dateTime.day().month(.wide))
        guard !isWide, let total else { return date }
        // Side by side they would break in the middle of the date.
        return "\(date)\n\(PlanTime.text(total))"
    }

    // MARK: Cards

    @ViewBuilder
    private var cards: some View {
        if isFree {
            Label(L("Free"), systemImage: "sun.max")
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textSecondary)
                .pill(palette.surface)
        } else if let count = numbers.cards(on: offset) {
            Button { showsCards = true } label: {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    if count == 0 {
                        Text("No cards", bundle: .module)
                            .amgiFont(.body)
                            .foregroundStyle(palette.textTertiary)
                    } else {
                        Label(L("\(count) cards"), systemImage: "rectangle.stack")
                            .amgiFont(.bodyEmphasis)
                            .foregroundStyle(palette.accent)
                    }
                    // With nothing else to do, it is the time of the day.
                    if count > 0, let minutes = numbers.minutes(on: offset), minutes != total {
                        Text(PlanTime.text(minutes))
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .lineLimit(1)
                .pill(count == 0 ? .clear : palette.accentSoft)
            }
            .buttonStyle(.plain)
            .disabled(count == 0)
            .popover(isPresented: $showsCards) { parts }
            .accessibilityIdentifier("plan.cards.\(offset)")
        }
    }

    /// Whose cards they are. Those of today can start here.
    private var parts: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            ForEach(numbers.parts(on: offset), id: \.row.id) { part in
                HStack(spacing: AmgiSpacing.lg) {
                    Text(part.row.name).foregroundStyle(palette.textPrimary)
                    Spacer(minLength: AmgiSpacing.lg)
                    Text(part.cards, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(palette.textSecondary)
                    if offset == 0 {
                        Button(L("Study"), systemImage: "play.fill") {
                            showsCards = false
                            actions.study(part.row.id)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.circle)
                        .accessibilityLabel(L("Study \(part.row.name)"))
                    }
                }
                .frame(minHeight: 44)
            }
            if offset > 0 {
                Text("If every answer is right. Cards you miss come on top.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .amgiFont(.body)
        .padding(AmgiSpacing.lg)
        .frame(minWidth: 280, maxWidth: 360)
        .presentationCompactAdaptation(.popover)
    }

    // MARK: Things to do

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(exams) { exam in
                Button { store.datingExam = exam } label: {
                    Label {
                        Text("Exam: \(exam.name)", bundle: .module).foregroundStyle(palette.textPrimary)
                    } icon: {
                        Image(systemName: "graduationcap.fill")
                            .foregroundStyle(palette.warning)
                            .frame(width: 44)
                    }
                    .labelStyle(.titleAndIcon)
                    .amgiFont(.bodyEmphasis)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("Changes the date"))
                .accessibilityIdentifier("plan.exam")
            }
            ForEach(tasks) { task in
                PlanTaskRow(task: task, store: store, showsFolder: isWide, actions: actions)
            }
            if tasks.isEmpty, exams.isEmpty, isFree {
                Text("No cards today. They come on the days around it.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .padding(.vertical, AmgiSpacing.md)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var total: Int? {
        let work = plan.plan.minutes(on: day), cards = isFree ? 0 : numbers.minutes(on: offset) ?? 0
        return work + cards == 0 ? nil : work + cards
    }

    @ViewBuilder
    private var time: some View {
        if let total {
            Text(PlanTime.text(total))
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
                .monospacedDigit()
                .accessibilityLabel(L("About \(PlanTime.text(total)) in all"))
        }
    }

    @ViewBuilder
    private var add: some View {
        if offset >= 0 {
            Button { actions.add(day) } label: {
                Image(systemName: "plus")
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.accent)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Add something to do on \(day.name())"))
            .accessibilityIdentifier("plan.add.\(offset)")
        }
    }
}

private extension View {
    func pill(_ colour: Color) -> some View {
        padding(.horizontal, AmgiSpacing.md)
            .padding(.vertical, AmgiSpacing.sm)
            .frame(minHeight: 44)
            .background(colour, in: .rect(cornerRadius: AmgiRadius.small))
            .contentShape(.rect)
    }
}

/// One thing to do: the circle ends it, the words open it.
struct PlanTaskRow: View {
    let task: PlanTask
    let store: FolderStore
    let showsFolder: Bool
    let actions: PlanActions

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    private var subject: Subject? { store.subjects.first { $0.id == task.subject } }
    private var isDone: Bool { task.done != nil }

    var body: some View {
        HStack(spacing: AmgiSpacing.xs) {
            Button { store.plan.toggle(task) } label: {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .amgiFont(.cardTitle)
                    .foregroundStyle(isDone ? palette.positive : palette.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(isDone ? L("Done") : L("Not done"))
            .accessibilityValue(task.title)
            .accessibilityIdentifier("plan.done")
            Button { task.source == nil ? actions.change(task) : actions.open(task) } label: {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(task.title)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(isDone ? palette.textSecondary : palette.textPrimary)
                        .strikethrough(isDone, color: palette.textSecondary)
                        .multilineTextAlignment(.leading)
                    if showsFolder { detail }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .accessibilityHint(task.source == nil ? L("Changes it") : L("Opens it"))
            .accessibilityIdentifier("plan.task")
            MoreMenu(for: task.title) { menu }
                .accessibilityIdentifier("plan.task.more")
        }
        .buttonStyle(.plain)
        .draggable(task.id.uuidString)
        .contextMenu { menu }
    }

    private var detail: some View {
        HStack(spacing: AmgiSpacing.xs) {
            if let subject {
                Circle()
                    .fill(store.settings(of: subject).tint.color(in: scheme))
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(subject.name)
            }
            Text(PlanTime.text(task.minutes))
        }
        .amgiFont(.caption)
        .foregroundStyle(palette.textSecondary)
        .lineLimit(1)
    }

    @ViewBuilder
    private var menu: some View {
        if task.source != nil {
            Button(L("Open"), systemImage: "doc.richtext") { actions.open(task) }
        }
        Button(L("Change…"), systemImage: "pencil") { actions.change(task) }
        if !isDone {
            let next = max(task.day, .today()).adding(1)
            Button(next == StudyDay.today().adding(1) ? L("Do It Tomorrow") : L("Do It One Day Later"), systemImage: "arrow.right") {
                store.plan.move([task], to: next)
            }
        }
        Button(L("Leave Out"), systemImage: "minus.circle", role: .destructive) { store.plan.leaveOut([task]) }
    }
}
