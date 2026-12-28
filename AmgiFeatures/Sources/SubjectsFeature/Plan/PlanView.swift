//
//  PlanView.swift
//  SubjectsFeature
//

package import AnkiKit
import AppCore
import AppShared
import DecksFeature
package import SwiftUI
import Theme
import UI

/// What to do on which day: the cards, which plan themselves, and everything
/// else, which people put there.
package struct PlanView: View {
    private enum Span: CaseIterable {
        case week, month

        var title: String {
            switch self {
            case .week: L("Week")
            case .month: L("Month")
            }
        }
    }

    private let store: FolderStore
    private let onStudy: (DeckID) -> Void

    @State private var numbers = PlanNumbers()
    @State private var span = Span.week
    @State private var chosen = StudyDay.today()
    @State private var editing: PlanTaskDraft?
    @State private var showsExams = false
    @State private var opened: DocumentModel?
    @State private var planned: PlannedExam?
    @State private var width: CGFloat = 0
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase

    package init(store: FolderStore, onStudy: @escaping (DeckID) -> Void) {
        self.store = store
        self.onStudy = onStudy
    }

    private struct LoadKey: Equatable {
        let generation: Int
        let settings: [Subject.ID: SubjectSettings]
        let free: Set<StudyDay>
        let today: StudyDay
    }

    private var plan: PlanStore { store.plan }
    private var isWide: Bool { width > 760 }

    package var body: some View {
        let today = StudyDay.today()
        ScrollView {
            VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                Picker(L("Show"), selection: $span) {
                    ForEach(Span.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                .accessibilityIdentifier("plan.span")
                PlanExamStrip(store: store)
                LeftOverBanner(plan: plan, today: today)
                switch span {
                case .week: week(from: today)
                case .month:
                    PlanMonth(store: store, numbers: numbers, today: today, chosen: $chosen, isWide: isWide, day: dayDetail)
                }
                if let error = numbers.error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .padding(.horizontal, AmgiSpacing.xl)
            .padding(.vertical, AmgiSpacing.lg)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .background(palette.background)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle(L("Plan"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showsExams = true } label: { BarLabel(L("Exams and Days Off"), systemImage: "calendar") }
                .accessibilityIdentifier("plan.exams")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { editing = .new(on: span == .month ? chosen : today) } label: {
                    Label(L("Add"), systemImage: "plus")
                }
                .accessibilityIdentifier("plan.add")
            }
        }
        .overlay(alignment: .bottom) {
            FeedbackToast(feedback: plan.note, onUndo: plan.undo, onDismiss: plan.hideNote)
                .animation(AmgiMotion.standard, value: plan.note)
        }
        .task(id: plan.note) {
            guard plan.note != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { plan.hideNote() }
        }
        .onAppear { store.load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.load() }
        }
        .task(id: LoadKey(generation: numbers.generation, settings: store.settings, free: plan.days.free, today: today)) {
            await numbers.load(folders: store.active, settings: store.settings, days: plan.days, today: today)
        }
        .sheet(item: $editing) { TaskSheet(store: store, numbers: numbers, draft: $0) }
        .sheet(isPresented: $showsExams) { ExamsAndDaysView(store: store) }
        .covers(with: $opened, onClose: store.load, onStudy: onStudy)
        .plannedExam($planned, store: store, onStudy: onStudy)
        .planError(plan)
    }

    // MARK: Week

    private func week(from today: StudyDay) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { offset in
                if offset > 0 { Divider() }
                PlanDayRow(
                    day: today.adding(offset), offset: offset, isWide: isWide, store: store, numbers: numbers,
                    actions: actions
                )
            }
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.card))
    }

    // MARK: Month

    private func dayDetail(_ day: StudyDay) -> some View {
        PlanDayRow(
            day: day, offset: StudyDay.today().days(to: day), isWide: false, store: store, numbers: numbers, actions: actions
        )
        .padding(.horizontal, AmgiSpacing.lg)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.card))
    }

    // MARK: Actions

    private var actions: PlanActions {
        PlanActions(
            study: onStudy,
            add: { editing = .new(on: $0) },
            change: { editing = .change($0) },
            open: open
        )
    }

    private func open(_ task: PlanTask) {
        do {
            planned = try store.plannedExam(task)
            if planned == nil { opened = try store.open(task) }
        } catch {
            plan.error = error.localizedDescription
        }
    }
}

/// What the rows of the plan can ask for.
struct PlanActions {
    let study: (DeckID) -> Void
    let add: (StudyDay) -> Void
    let change: (PlanTask) -> Void
    let open: (PlanTask) -> Void
}

extension FolderStore {
    func exams(on day: StudyDay) -> [Subject] {
        active.filter { settings(of: $0).examDate.map { StudyDay($0) } == day }
    }

    /// The document of a task, at its first page.
    func open(_ task: PlanTask) throws -> DocumentModel? {
        guard let source = task.source else { return nil }
        guard let (subject, file) = files.find(source, in: places) else { throw SubjectFileError.gone(source.name) }
        let model = try open(file, of: subject)
        // The place where someone stopped, when it is inside the task.
        if task.pages?.contains(model.currentPage) != true { model.show(source) }
        return model
    }
}

extension View {
    func planError(_ plan: PlanStore) -> some View {
        subjectError(Binding { plan.error } set: { plan.error = $0 })
    }
}

// MARK: - Above the days

/// The exams that are still to come, the nearest first.
struct PlanExamStrip: View {
    let store: FolderStore

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    private var exams: [(subject: Subject, date: Date)] {
        store.active.compactMap { subject in
            guard let date = store.settings(of: subject).examDate, HomeNumbers.days(until: date) >= 0 else { return nil }
            return (subject, date)
        }
        .sorted { $0.date < $1.date }
    }

    var body: some View {
        let exams = exams
        if !exams.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: AmgiSpacing.md)], spacing: AmgiSpacing.md) {
                ForEach(exams, id: \.subject.id) { exam in
                    Button { store.datingExam = exam.subject } label: { tile(exam.subject, exam.date) }
                        .buttonStyle(.plain)
                        .accessibilityHint(L("Changes the date"))
                }
            }
        }
    }

    private func tile(_ subject: Subject, _ date: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.sm) {
            Circle()
                .fill(store.settings(of: subject).tint.color(in: scheme))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(subject.name)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Text("\(date.formatted(.dateTime.weekday(.abbreviated).day().month(.wide))), \(ExamText.left(date))")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(AmgiSpacing.md)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Things from days that are over. Nothing moves without being asked.
struct LeftOverBanner: View {
    let plan: PlanStore
    let today: StudyDay

    @Environment(\.palette) private var palette

    var body: some View {
        let left = plan.plan.leftOver(on: today)
        if let first = left.first {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AmgiSpacing.md) {
                    text(first, count: left.count).fixedSize()
                    Spacer(minLength: AmgiSpacing.md)
                    buttons(left).fixedSize()
                }
                VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                    text(first, count: left.count)
                    buttons(left)
                }
            }
            .padding(AmgiSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.warning.opacity(0.14), in: .rect(cornerRadius: AmgiRadius.inset))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("plan.leftOver")
        }
    }

    private func text(_ first: PlanTask, count: Int) -> some View {
        Label {
            Text(count == 1 ? L("“\(first.title)” is left over from \(first.day.name(from: today)).") : L("\(count) things are left over."))
                .foregroundStyle(palette.textPrimary)
        } icon: {
            Image(systemName: "clock").foregroundStyle(palette.warning)
        }
        .amgiFont(.body)
    }

    private func buttons(_ left: [PlanTask]) -> some View {
        HStack(spacing: AmgiSpacing.sm) {
            Button(L("Leave Out")) { plan.leaveOut(left) }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("plan.leaveOut")
            Button(L("Move to Today")) { plan.move(left, to: today) }
                .buttonStyle(.amgiProminent)
                .accessibilityIdentifier("plan.moveToToday")
        }
        .buttonBorderShape(.capsule)
    }
}
