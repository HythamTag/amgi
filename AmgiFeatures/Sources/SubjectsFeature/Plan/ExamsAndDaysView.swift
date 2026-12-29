//
//  ExamsAndDaysView.swift
//  SubjectsFeature
//

import AppCore
import AppShared
import DecksFeature
import SwiftUI
import Theme
import UI

/// All dates in one place: exams, the week, and days without cards.
struct ExamsAndDaysView: View {
    let store: FolderStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @State private var month = StudyDay.today()
    @State private var week = StudyDays.fullWeek
    /// What the decks have now; `nil` when they differ.
    @State private var saved: [DayLoad]?
    @State private var hasLoaded = false
    @State private var error: String?
    /// A sheet can't open the question of the screen below it.
    @State private var dated: Subject?

    private var plan: PlanStore { store.plan }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    exams
                    if hasLoaded { days }
                    freeDays
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("Exams and Days Off"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } }
            }
        }
        .task {
            do {
                saved = try await StudyWeek().load()
                week = saved ?? StudyDays.fullWeek
                hasLoaded = true
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
            }
        }
        .task(id: week) {
            guard hasLoaded, week != saved else { return }
            // Several taps are one change.
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await save()
        }
        .onDisappear { if hasLoaded, week != saved, saved != nil { Task { await save() } } }
        .sheet(item: $dated) { ExamDateSheet(store: store, subject: $0) }
        .subjectError($error)
    }

    // MARK: Exams

    private var exams: some View {
        Section {
            ForEach(store.active.sorted { HomeNumbers.order(store.settings(of: $0).examDate, before: store.settings(of: $1).examDate) }) { subject in
                let settings = store.settings(of: subject)
                Button { dated = subject } label: {
                    HStack(spacing: AmgiSpacing.md) {
                        Circle()
                            .fill(settings.tint.color(in: scheme))
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                            Text(subject.name).foregroundStyle(palette.textPrimary)
                            if let exam = settings.examDate {
                                Text(exam, format: .dateTime.weekday(.abbreviated).day().month(.wide).hour().minute())
                                    .amgiFont(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                        Spacer(minLength: 0)
                        Text(settings.examDate.map { ExamText.left($0) } ?? L("Add a Date"))
                            .foregroundStyle(settings.examDate == nil ? palette.accent : palette.textSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .accessibilityIdentifier("plan.exam.\(subject.name)")
            }
        } header: {
            Text("Exams", bundle: .module)
        } footer: {
            if store.active.isEmpty { Text("An exam belongs to a folder. Make a folder first.", bundle: .module) }
        }
    }

    // MARK: Days

    @ViewBuilder
    private var days: some View {
        WeekSection(days: $week)
        if saved == nil {
            Text("Your decks have different days now. A tap makes them the same for all decks.", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func save() async {
        do {
            try await StudyWeek().save(week)
            saved = week
            plan.change { $0.days.week = week }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func removeButton(_ holiday: ClosedRange<StudyDay>) -> some View {
        Button(L("Remove"), systemImage: "minus.circle", role: .destructive) {
            plan.change { plan in plan.days.free = plan.days.free.filter { !holiday.contains($0) } }
        }
    }

    private var freeDays: some View {
        Section {
            MonthGrid(month: $month, spacing: AmgiSpacing.xs) { cell($0) }
            ForEach(holidays, id: \.lowerBound) { holiday in
                HStack {
                    LabeledContent(name(holiday)) {
                        Text("\(holiday.lowerBound.days(to: holiday.upperBound) + 1) days", bundle: .module)
                    }
                    MoreMenu(for: name(holiday)) { removeButton(holiday) }
                }
                .swipeActions { removeButton(holiday) }
            }
        } header: {
            Text("Free Days", bundle: .module)
        } footer: {
            Text("Tap a day to make it free. Its cards come on the days around it, never after an exam.", bundle: .module)
        }
    }

    private var holidays: [ClosedRange<StudyDay>] {
        let today = StudyDay.today()
        return plan.days.holidays.filter { $0.upperBound >= today }
    }

    private func name(_ holiday: ClosedRange<StudyDay>) -> String {
        func text(_ day: StudyDay) -> String { day.date().formatted(.dateTime.day().month(.wide)) }
        return holiday.lowerBound == holiday.upperBound
            ? text(holiday.lowerBound) : L("\(text(holiday.lowerBound)) to \(text(holiday.upperBound))")
    }

    private func cell(_ day: StudyDay) -> some View {
        let isFree = plan.days.free.contains(day), isPast = day < .today()
        let isExam = store.settings.values.contains { $0.examDate.map { StudyDay($0) } == day }
        return Button { plan.setFree(!isFree, day) } label: {
            Text(day.day, format: .number)
                .amgiFont(isExam || isFree ? .bodyEmphasis : .body)
                .foregroundStyle(isFree ? palette.warning : isPast ? palette.textSecondary : palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isFree ? palette.warning.opacity(0.18) : .clear, in: .rect(cornerRadius: AmgiRadius.small))
                .overlay(alignment: .bottom) {
                    if isExam { Circle().fill(palette.accent).frame(width: 5, height: 5).padding(.bottom, AmgiSpacing.xs) }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isPast)
        .accessibilityLabel(day.date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue([isExam ? L("Exam") : nil, isFree ? L("free") : nil].compactMap(\.self).formatted(.list(type: .and)))
        .accessibilityIdentifier("plan.free.\(day.month)-\(day.day)")
    }
}
