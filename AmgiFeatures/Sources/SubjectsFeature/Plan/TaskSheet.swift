//
//  TaskSheet.swift
//  SubjectsFeature
//

import AppCore
import DecksFeature
import PDFKit
import SwiftUI
import Theme
import UI

/// What the sheet starts with.
enum PlanTaskDraft: Identifiable {
    case new(on: StudyDay)
    case file(SubjectFile, Subject)
    case change(PlanTask)

    var id: String {
        switch self {
        case .new: "new"
        case .file(let file, _): file.id
        case .change(let task): task.id.uuidString
        }
    }
}

/// Something to do: what, from which file, and when.
struct TaskSheet: View {
    let store: FolderStore
    let numbers: PlanNumbers
    let draft: PlanTaskDraft

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var task: PlanTask
    /// `nil` when the file has no pages to choose from.
    @State private var pageCount: Int?
    /// Counted from one, as people see them.
    @State private var first: Int32 = 1
    @State private var last: Int32 = 1
    @State private var isSpread = false
    @State private var pagesPerDay: Int32 = 20
    /// The guess stays until someone changes the minutes.
    @State private var hasOwnMinutes = false
    @State private var error: String?

    init(store: FolderStore, numbers: PlanNumbers, draft: PlanTaskDraft) {
        self.store = store
        self.numbers = numbers
        self.draft = draft
        switch draft {
        case .new(let day): _task = State(initialValue: PlanTask(kind: .read, day: day, minutes: 30))
        case .file(_, let subject):
            _task = State(initialValue: PlanTask(kind: .read, subject: subject.id, day: .today(), minutes: 30))
        case .change(let task):
            _task = State(initialValue: task)
            _hasOwnMinutes = State(initialValue: true)
        }
    }

    private var isNew: Bool { if case .change = draft { false } else { true } }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    what
                    if task.source != nil, pageCount != nil, task.kind == .read { pages }
                    when
                    time
                    if !isNew {
                        Section {
                            Button(L("Leave Out"), role: .destructive) {
                                store.plan.leaveOut([task])
                                dismiss()
                            }
                        }
                    }
                }
                .groupedRows()
            }
            .groupedPage()
            .navigationTitle(L("Something to Do"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saveTitle, action: save)
                        .disabled(!canSave)
                        .accessibilityIdentifier("plan.save")
                }
            }
        }
        .onAppear(perform: start)
        // Only the plan has them already.
        .task {
            guard !numbers.hasLoaded else { return }
            await numbers.load(folders: store.active, settings: store.settings, days: store.plan.days)
        }
        .onChange(of: task.kind) { guess() }
        .onChange(of: first) { guess() }
        .onChange(of: last) { guess() }
        .subjectError($error)
    }

    // MARK: What

    private var what: some View {
        Section {
            Picker(L("What"), selection: $task.kind) {
                ForEach(PlanTask.Kind.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("plan.kind")
            NavigationLink {
                FileChooser(store: store) { file, subject in choose(file, of: subject) }
            } label: {
                LabeledContent(L("From")) {
                    Text(task.source?.name ?? (needsFile ? L("Choose a File") : L("No File")))
                }
            }
            .accessibilityIdentifier("plan.file")
            if task.source != nil, !needsFile {
                Button(L("Without a File")) { task.source = nil }
            }
            if task.kind != .read {
                TextField(task.kind.hint, text: $task.words)
                    .accessibilityIdentifier("plan.words")
            }
            if task.source == nil {
                Picker(L("Folder"), selection: $task.subject) {
                    Text("None", bundle: .module).tag(String?.none)
                    ForEach(store.subjects) { Text($0.name).tag(Optional($0.id)) }
                }
            }
        }
    }

    private var needsFile: Bool { task.kind == .read }

    private var pages: some View {
        Section {
            NumberRow(title: L("From page"), value: $first, range: 1...max(1, last))
            NumberRow(title: L("To page"), value: $last, range: first...Int32(max(pageCount ?? 1, Int(first))))
            if isNew, Int(last) - Int(first) >= 5 {
                Toggle(L("Spread it over several days"), isOn: $isSpread.animation(AmgiMotion.standard))
                    .accessibilityIdentifier("plan.spread")
                if isSpread { NumberRow(title: L("Pages a day"), value: $pagesPerDay, range: 1...500) }
            }
        } footer: {
            if let end = parts.last, parts.count > 1 {
                Text("You finish on \(end.day.name()).", bundle: .module)
            }
        }
    }

    // MARK: When

    private var when: some View {
        Section {
            HStack(spacing: AmgiSpacing.sm) {
                ForEach(0..<3, id: \.self) { offset in
                    let day = StudyDay.today().adding(offset), isChosen = task.day == day
                    Button(day.name()) { task.day = day }
                        .buttonStyle(.bordered)
                        .tint(isChosen ? palette.accent : palette.textSecondary)
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .buttonBorderShape(.capsule)
            DatePicker(L("Day"), selection: date, in: StudyDay.today().date()..., displayedComponents: .date)
        } header: {
            Text("When", bundle: .module)
        } footer: {
            if store.plan.days.free.contains(task.day) { Text("This is a free day.", bundle: .module) }
        }
    }

    private var date: Binding<Date> {
        Binding { task.day.date() } set: { task.day = StudyDay($0) }
    }

    private var time: some View {
        Section {
            Stepper(value: minutes, in: 5...600, step: 5) {
                LabeledContent(L("Takes about")) { Text(PlanTime.text(task.minutes)).monospacedDigit() }
            }
            .accessibilityIdentifier("plan.minutes")
        } footer: {
            if let load { Text(load) }
        }
    }

    private var minutes: Binding<Int> {
        Binding { task.minutes } set: {
            task.minutes = $0
            hasOwnMinutes = true
        }
    }

    /// What the first day looks like with this in it.
    /// `nil` as long as nobody knows how long the cards take.
    private var load: String? {
        guard let part = parts.first else { return nil }
        let day = part.day, offset = StudyDay.today().days(to: day)
        guard let cards = numbers.minutes(on: offset) else { return nil }
        let others = store.plan.plan.tasks(on: day).filter { $0.done == nil && $0.id != task.id }.reduce(0) { $0 + $1.minutes }
        let all = PlanTime.text(part.minutes + others + cards)
        return offset == 0 ? L("With your cards, today takes about \(all).") : L("With your cards, that day takes about \(all).")
    }

    // MARK: Saving

    private var finished: PlanTask {
        var task = task
        if task.kind == .read { task.words = "" }
        guard task.kind == .read, let count = pageCount, task.source != nil else {
            task.lastPage = nil
            return task
        }
        task.source?.page = Int(first) - 1
        if task.source?.page != 0 { task.source?.sheet = nil }
        task.lastPage = first == 1 && Int(last) == count && !isSpread ? nil : Int(last) - 1
        return task
    }

    private var parts: [PlanTask] {
        isSpread && isNew ? finished.spread(pagesPerDay: Int(pagesPerDay), days: store.plan.days) : [finished]
    }

    private var canSave: Bool {
        // While someone types, a number can be too small.
        if needsFile { return task.source != nil && (pageCount == nil || (1...max(1, last)).contains(first) && last > 0) }
        return task.source != nil || task.kind == .exam || !task.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var saveTitle: String {
        guard isNew else { return L("Save") }
        let count = parts.count
        return count > 1 ? L("Add \(count) Days") : L("Add")
    }

    private func save() {
        let parts = parts
        store.plan.change { plan in parts.forEach { plan.set($0) } }
        if store.plan.error == nil { dismiss() }
    }

    // MARK: The file

    private func start() {
        guard pageCount == nil else { return }
        switch draft {
        case .new: break
        case .file(let file, let subject): choose(file, of: subject)
        case .change(let task):
            guard let source = task.source, let (subject, file) = store.files.find(source, in: store.places) else { return }
            pageCount = store.files.pageCount(of: file, in: subject)
            last = Int32(clamping: (task.lastPage ?? (pageCount ?? 1) - 1) + 1)
            first = Int32(clamping: min(source.page + 1, Int(last)))
        }
    }

    private func choose(_ file: SubjectFile, of subject: Subject) {
        do {
            task.source = PageItem.Source(
                subject: subject.id, file: file.id, name: file.name, page: 0, sheet: nil, rect: .zero,
                document: try store.files.makeIdentity(of: file, in: subject), box: nil
            )
            task.subject = subject.id
            pageCount = store.files.pageCount(of: file, in: subject)
            first = 1
            last = Int32(clamping: pageCount ?? 1)
            isSpread = false
            guess()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func guess() {
        guard !hasOwnMinutes else { return }
        task.minutes = switch task.kind {
        case .read: pageCount == nil ? 30 : PlanTask.minutes(forPages: max(1, Int(last) - Int(first) + 1))
        case .solve, .other: 30
        case .exam: 60
        }
    }
}

extension SubjectFiles {
    /// `nil` for a board and a map, which are one large page.
    func pageCount(of file: SubjectFile, in subject: Subject) -> Int? {
        if file.isBoard || file.isMap { return nil }
        if file.isNotebook { return writing(on: file, of: subject).loadIndex().notebook?.pages.count }
        return PDFDocument.readable(file.url)?.pageCount
    }
}

private extension PlanTask.Kind {
    var label: String {
        switch self {
        case .read: L("Read")
        case .solve: L("Solve")
        case .exam: L("Old Exam")
        case .other: L("Other")
        }
    }

    var hint: String {
        switch self {
        case .read: ""
        case .solve: L("Which one, such as “Exercise 2”")
        case .exam: L("Which one, such as “Winter 2025”")
        case .other: L("What do you want to do?")
        }
    }
}

/// Every file of every folder, with a search.
private struct FileChooser: View {
    let store: FolderStore
    let onChoose: (SubjectFile, Subject) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var all: [(subject: Subject, files: [SubjectFile])] = []
    @State private var search = ""

    var body: some View {
        List {
            ForEach(found, id: \.subject.id) { part in
                Section(part.subject.name) {
                    ForEach(part.files) { file in
                        Button {
                            onChoose(file, part.subject)
                            dismiss()
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                                    Text(file.name).foregroundStyle(palette.textPrimary)
                                    if !file.folder.isEmpty {
                                        Text(file.folder.replacingOccurrences(of: "/", with: " › "))
                                            .amgiFont(.caption)
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                }
                            } icon: {
                                Image(systemName: file.symbol).foregroundStyle(palette.accent)
                            }
                        }
                        .accessibilityIdentifier("plan.file.\(file.name)")
                    }
                }
                .groupedRows()
            }
        }
        .groupedPage()
        .overlay {
            if found.isEmpty {
                ContentUnavailableView(
                    search.isEmpty ? L("No Files Yet") : L("Nothing Found"), systemImage: "doc",
                    description: Text(search.isEmpty ? L("Add PDFs to a folder first.") : L("Try another word."))
                )
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
        .navigationTitle(L("Choose a File"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            all = store.subjects.map { subject in
                let contents = store.files.contents(of: subject)
                return (subject, contents.documents + contents.notebooks)
            }
        }
    }

    private var found: [(subject: Subject, files: [SubjectFile])] {
        let word = search.trimmingCharacters(in: .whitespaces)
        return all.compactMap { part in
            let files = word.isEmpty ? part.files : part.files.filter { $0.id.localizedStandardContains(word) }
            return files.isEmpty ? nil : (part.subject, files)
        }
    }
}
